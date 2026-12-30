using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Weather;

public readonly record struct Tide(double Level, double Rise)
{
    public const double Range = 1.85, Period = 840;
    private const double Omega = Tau / Period;

    private static double Phase(double seconds, long seed) =>
        (seconds % Period * Omega + Tau * Rain.Draw(seed, 0, 51)) % Tau;

    public static Tide At(double seconds, long seed)
    {
        var (s, c) = SinCos(Phase(seconds, seed));
        return new(Range * s, Range * Omega * c);
    }

    /// <summary>Seconds until the tide next crosses a surveyed height.
    /// Use the lowest point of a route to forecast its opening or closing.</summary>
    public static double Due(double height, double seconds, long seed)
    {
        if (Abs(height) >= Range) return double.PositiveInfinity;
        double phase = Phase(seconds, seed), up = Asin(height / Range);
        double Until(double a)
        {
            double d = (a - phase + 2 * Tau) % Tau;
            return d < 1e-12 ? Period : d / Omega;
        }
        return Min(Until(up), Until(PI - up));
    }
}

/// <summary>Unit vector pointing inland and height of an adjacent bar
/// above the local bed. Use zero relief on a uniform beach.</summary>
public readonly record struct Beach(double X, double Z, double BarRelief);
public readonly record struct Surface(double Level, double X, double Z, double Rise);

/// <summary>Two crossing swells and wind chop. Frequencies are close to
/// sqrt(g k). Vary their weights, keeping phase continuous across squalls.</summary>
public readonly record struct Sea
{
    private readonly record struct Wave(double X, double Z, double K, double Omega)
    {
        public (double Sin, double Cos) Sample(double x, double z, double time) =>
            SinCos(K * (X * x + Z * z) - (Omega * time % Tau));
    }

    private static readonly Wave West = new(.8, -.6, .082, .897);
    private static readonly Wave East = new(-.96, .28, .214, 1.449);
    private static readonly Wave Wind = new(-.357, .934, .93, 3.02);

    private readonly double _seconds;
    private readonly long _seed;
    private readonly Motion _west, _east, _chop;
    public Tide Tide { get; }

    // Carry d/dt through the envelope and breaking limit too. The wheel
    // can get vertical speed without a second sample or a previous tick.
    private readonly record struct Motion(double Value, double Rate)
    {
        public static implicit operator Motion(double a) => new(a, 0);
        public static Motion operator +(Motion a, Motion b) => new(a.Value + b.Value, a.Rate + b.Rate);
        public static Motion operator -(Motion a, Motion b) => new(a.Value - b.Value, a.Rate - b.Rate);
        public static Motion operator *(Motion a, Motion b) =>
            new(a.Value * b.Value, a.Rate * b.Value + a.Value * b.Rate);

        public Motion SmoothStep(double lo, double hi)
        {
            double u = Clamp((Value - lo) / (hi - lo), 0, 1);
            return new(u * u * (3 - 2 * u), Rate * 6 * u * (1 - u) / (hi - lo));
        }
    }

    private Sea(double seconds, long seed)
    {
        _seconds = seconds;
        _seed = seed;
        Tide = Tide.At(seconds, seed);
        Motion Cycle(double period, int lane)
        {
            double speed = Tau / period;
            var (s, c) = SinCos(seconds * speed + Tau * Rain.Draw(seed, 0, lane));
            return new(.5 + .5 * s, .5 * c * speed);
        }
        _west = .09 + .28 * Cycle(613, 52);
        _east = .08 + .21 * Cycle(407, 53);
        _chop = .025 + .065 * Cycle(193, 54);
    }

    public static Sea At(double seconds, long seed) => new(seconds, seed);

    private Motion Storm(double x, double z)
    {
        double dx = x + 2250, dz = z - 1550;
        double age = Rain.SwellAge(_seconds - Sqrt(dx * dx + dz * dz) / 24, _seed);
        return new Motion(Abs(age), Sign(age)).SmoothStep(130, 0);
    }

    /// <summary>Offshore crest-to-trough envelope, amplitude-weighted
    /// period and travel direction of the swell, then wind chop amplitude.</summary>
    public (double Height, double Period, double X, double Z, double Chop) State(double x, double z)
    {
        double storm = Storm(x, z).Value;
        double a = _west.Value + 1.1 * storm, b = _east.Value;
        double dx = a * West.X + b * East.X, dz = a * West.Z + b * East.Z;
        double length = Sqrt(dx * dx + dz * dz);
        return (2 * (a + b), Tau * (a / West.Omega + b / East.Omega) / (a + b),
            dx / length, dz / length, _chop.Value + .1 * storm);
    }

    /// <summary>Use still-water depth (tide minus bed, signed) and the
    /// filtered shore.bin swell share. Positive rise is up in m/s.</summary>
    public Surface Sample(double x, double z, double depth, double exposure, Beach beach)
    {
        var storm = Storm(x, z);
        Motion a = (_west + 1.1 * storm) * exposure;
        Motion b = _east * exposure;
        Motion c = (_chop + .1 * storm) * (.25 + .75 * exposure);
        var (s, u) = West.Sample(x, z, _seconds);
        var (t, v) = East.Sample(x, z, _seconds);
        var (r, w) = Wind.Sample(x, z, _seconds);
        Motion p = new(s, -West.Omega * u), q = new(t, -East.Omega * v), chop = new(r, -Wind.Omega * w);
        Motion d = new(depth, Tide.Rise);
        Motion shallow = d.SmoothStep(5, .3);
        Motion reach = d.SmoothStep(-.55, 0);
        // The second harmonic sharpens the crest. Bleed energy in the
        // breaker zone, retaining a last wash above still water.
        Motion limit = reach * (.15 + .85 * d.SmoothStep(0, 3.5));
        Motion wave = limit * (a * (p + .32 * shallow * (p * p - .5)) + b * q + c * chop);
        Motion wash = reach * d.SmoothStep(1.3, 0) * exposure;
        Motion y = wave + wash * (.11 + .16 * p + .08 * q);
        double wet = Smooth(0, .18, depth + y.Value);
        double surge = wash.Value * (1.6 * s + .8 * t - .35);
        double rip = 2.6 * exposure * Smooth(.3, 1.6, beach.BarRelief) * Smooth(.15, .9, depth) *
            (1 - Smooth(2, 5, depth)) * (.45 + .55 * storm.Value);
        double ax = a.Value * West.Omega * s, bx = b.Value * East.Omega * t, cx = c.Value * Wind.Omega * r;
        return new(Tide.Level + y.Value,
            wet * (ax * West.X + bx * East.X + cx * Wind.X + (surge - rip) * beach.X),
            wet * (ax * West.Z + bx * East.Z + cx * Wind.Z + (surge - rip) * beach.Z),
            Tide.Rise + y.Rate);
    }
}
