using Slipcrest.Simulation.Terrain;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Simulation.Weather;

internal readonly record struct Lightning(double Time, double X, double Z);

/// <summary>
/// One shower. It trails a dust storm along the same path, far enough behind that dust and rain
/// never share ground, and it leaves out what the next storm will cross, for that lifts its dust
/// from dry sand. All numbers that decide how often and how hard it rains are in this file.
/// shaders/showers.gdshaderinc repeats the curves.
/// </summary>
internal readonly record struct Shower
{
    // A thunderstorm follows one of every so many dust storms, which pass every eight minutes,
    // and a light shower follows this share of the others.
    private const int Every = 3;
    private const double Light = .35;
    // Under "Rain" one thunderstorm follows the other, with this many seconds to the first drops.
    private const double First = 15;

    /// <summary>Seconds after the last drop by which everything is dry.</summary>
    internal const double Longest = 420;
    // What a surface holds until it shines, in millimetres.
    private const double Film = .15;
    private const double Slow = 1 / StormFront.Speed;
    // How far along the path from the middle of the island it begins to fall apart, and is gone.
    private const double Fades = 3100, Gone = 4300;
    private const int Strikes = 7;

    // Where the thunderstorms aim: the river, the canyons and the dunes.
    private static readonly (double X, double Z)[] Aims = [(-700, -480), (100, 1500), (900, 100)];

    /// <summary>The way it goes, in the plane. Both are zero where it stands still over everything.</summary>
    internal double X { get; private init; }
    internal double Z { get; private init; }
    /// <summary>The second at which it begins to fall in the middle of the island, and how long it falls on one spot.</summary>
    internal double Start { get; private init; }
    internal double Long { get; private init; }
    /// <summary>Its middle, off the path through the middle of the island, and half its width.</summary>
    internal double Centre { get; private init; }
    internal double Wide { get; private init; }
    /// <summary>Millimetres an hour at its height.</summary>
    internal double Peak { get; private init; }
    internal StormFront Next { get; private init; }
    private long Seed { get; init; }

    internal bool Thunder => Peak > 60;

    // Any draw at once, whoever joins when.
    private static double Draw(long seed, long n, int lane)
    {
        ulong z = (ulong)seed + (ulong)n * 0x9E3779B97F4A7C15 + (ulong)lane * 0xD1B54A32D192ED03;
        z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9;
        z = (z ^ z >> 27) * 0x94D049BB133111EB;
        return ((z ^ z >> 31) >> 11) * (1.0 / (1UL << 53));
    }

    /// <summary>The shower behind one storm of the ride. Most have none.</summary>
    internal static Shower Behind(int pass, long seed)
    {
        double Pick(int lane) => Draw(seed, pass, lane);
        int group = (pass - 1) / Every;
        // Behind the first or the second of each group, so two thunderstorms never follow each other.
        bool thunder = (int)(2 * Draw(seed, group, 1)) == pass - 1 - Every * group;
        if (!thunder && Pick(2) >= Light) return default;
        var (storm, next) = (StormFront.Make(pass, seed), StormFront.Make(pass + 1, seed));
        double off = 3600 * (Pick(3) - .5);
        if (thunder)
        {
            // It goes where the next storm does not, a little less often to the dunes.
            double least = double.PositiveInfinity;
            for (int i = 0; i < Aims.Length; i++)
            {
                var (x, z) = Aims[i];
                double taken = next.Reach(x, z) + .8 * Pick(10 + i) + (i == 2 ? .25 : 0);
                if (taken >= least) continue;
                least = taken;
                off = x * storm.Path.Z - z * storm.Path.X + 500 * (Pick(3) - .5);
            }
        }
        return new()
        {
            X = storm.Path.X, Z = storm.Path.Z, Centre = off, Next = next, Seed = seed + pass,
            Start = storm.Start - storm.Birth * Slow + 95 + (thunder ? 60 : 200) * Pick(4),
            Long = thunder ? 95 + 20 * Pick(5) : 50 + 40 * Pick(5),
            Wide = thunder ? 2000 : 800 + 600 * Pick(6),
            Peak = thunder ? 120 + 40 * Pick(7) : 6 + 10 * Pick(7)
        };
    }

    /// <summary>A thunderstorm over the whole island at once.</summary>
    internal static Shower Everywhere(int pass, long seed) => new()
    {
        Start = First + (pass - 1) * StormFront.Period, Long = 200 + 30 * Draw(seed, pass, 5),
        Wide = double.PositiveInfinity, Peak = 110 + 40 * Draw(seed, pass, 7), Seed = seed + pass
    };

    internal static int PassAt(double seconds) => 1 + (int)Floor((seconds - First) / StormFront.Period);

    /// <summary>Seconds since its first drop fell on a spot. Negative before that.</summary>
    internal double Age(double x, double z, double seconds) => seconds - Start - (x * X + z * Z) * Slow;

    /// <summary>How hard it falls there at its height, in mm/h.</summary>
    internal double Strength(double x, double z)
    {
        double side = Abs(x * Z - z * X - Centre) / Wide;
        return side >= 1 ? 0 : Peak * (1 - Smooth(.15, 1, side)) * (1 - Smooth(Fades, Gone, Abs(x * X + z * Z))) * (1 - Next.Reach(x, z));
    }

    /// <summary>How dark its cloud is over a spot, from 0 to 1. It reaches farther than the rain on all sides.</summary>
    internal double Cover(double x, double z, double seconds)
    {
        double middle = seconds - Start - .5 * Long, along = (middle - (x * X + z * Z) * Slow) / (.5 * Long + 30), across = (x * Z - z * X - Centre) / (.95 * Wide);
        return Clamp(Peak / 90, .3, 1) * (1 - Smooth(3600, 5600, Abs(middle) * StormFront.Speed)) * (1 - Smooth(.62, 1, Sqrt(along * along + across * across)));
    }

    /// <summary>The share of its height at one moment.</summary>
    internal double Swells(double age)
    {
        double u = Clamp(age / Long, 0, 1);
        return 16 * u * u * (1 - u) * (1 - u);
    }

    // Integrals of that curve, and of it times u and the square of u.
    private static double Sum(double u) => 16 * u * u * u * (1.0 / 3 + u * (-.5 + u / 5));
    private static double Moment(double u) => 16 * u * u * u * u * (.25 + u * (-.4 + u / 6));
    private static double Square(double u) => 16 * u * u * u * u * u * (.2 + u * (-1.0 / 3 + u / 7));

    /// <summary>The share of an hour at its height that is still in ground which lets each drop go
    /// within so many seconds, at first faster than at last.</summary>
    internal double Kept(double age, double life)
    {
        if (age <= 0 || age >= Long + life) return 0;
        double a = Max(0, (age - life) / Long), b = Min(1, age / Long), p = 1 - age / life, q = Long / life;
        return Max(0, p * p * (Sum(b) - Sum(a)) + 2 * p * q * (Moment(b) - Moment(a)) + q * q * (Square(b) - Square(a))) * Long / 3600;
    }

    /// <summary>How wet so many millimetres make a surface, from 0 to 1.</summary>
    internal static double Wets(double millimetres) => 1 - Exp(-millimetres / Film);

    /// <summary>A thunderstorm strikes a few times around its middle.</summary>
    internal Lightning Strike(int i)
    {
        long seed = Seed;
        double Pick(int lane) => Draw(seed, i, 20 + lane);
        double part = (i + .2 + .6 * Pick(0)) / Strikes, time = Start + Long * (.2 + .6 * part);
        if (X == 0 && Z == 0) return new(time, 5000 * (Pick(1) - .5), 5000 * (Pick(2) - .5));
        double along = 5600 * (part - .5), across = Centre + .9 * Wide * (Pick(1) - .5);
        return new(Start + Long * (.3 + .3 * Pick(2)) + along * Slow, X * along + Z * across, Z * along - X * across);
    }

    /// <summary>The last time that it struck before this second.</summary>
    internal Lightning Struck(double seconds)
    {
        var last = new Lightning(double.NegativeInfinity, 0, 0);
        if (!Thunder) return last;
        for (int i = 0; i < Strikes; i++)
            if (Strike(i) is var bolt && bolt.Time <= seconds && bolt.Time > last.Time && Strength(bolt.X, bolt.Z) > 40) last = bolt;
        return last;
    }
}
