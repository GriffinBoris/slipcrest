using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>
/// A dust storm that builds over the eastern dunes and crosses the island.
/// Its line lies straight across the wind and passes the centre of the map at
/// age zero. Everything it does at a point follows from how long ago the line
/// went by, so every rider and replica meets it at the same place.
/// shaders/storm.gdshaderinc repeats these curves.
/// </summary>
public readonly record struct StormFront
{
    public const double Speed = 23, Force = 14, Period = 720;
    // Seconds for the gale to rise, hold and fall as it passes one point.
    private const double Rise = 8, Hold = 52, Fall = 24;
    // The trade wind blows from the east-southeast and has laid the dunes of The Blow.
    internal const double X = -.949, Z = -.3153;
    public static readonly Vector3 Downwind = new((float)X, 0, (float)Z), Crosswind = new((float)Z, 0, (float)-X);

    // Whether any of its dust is over the map.
    public bool Live => _blows && Age is > -112 and < 250;
    private readonly bool _blows;
    public double Age { get; }
    // Storms since the ride began. Wind travel keeps adding up across them.
    public double Passes { get; }

    private StormFront(double age, double passes) => (Age, Passes, _blows) = (age, passes, true);

    private static double Phase(double seconds, long seed) => seconds - 150 - seed % 90 + 340;

    public static double AgeAt(double seconds, long seed) => Mathf.PosMod(Phase(seconds, seed), Period) - 340;

    public static StormFront At(double seconds, long seed)
    {
        double phase = Phase(seconds, seed) / Period;
        return new(AgeAt(seconds, seed), Floor(phase));
    }

    // Metres down the wind from the centre of the map.
    private static double Along(Vector3 p) => p.X * X + p.Z * Z;

    /// <summary>Metres downwind of the map's centre to the wall and to the thin end of the tail.</summary>
    public (double Front, double Back) Reach => (Age * Speed, Age * Speed - 1370);

    // The storm lifts its dust from the open dunes behind Long Beach and drops it
    // again over the western sea.
    private static double Presence(double along) => Smooth(-2500, -1700, along) * (1 - Smooth(2800, 3900, along));

    // The integral of a smooth step that takes the given time to rise.
    private static double Ramp(double t, double length)
    {
        if (t >= length) return t - .5 * length;
        double u = Max(0, t / length);
        return length * u * u * u * (1 - .5 * u);
    }

    private static double Blown(double age) => Ramp(age, Rise) - Ramp(age - Hold, Fall);

    /// <summary>How thick the dust hangs at a point, from clear air to one.</summary>
    public double Veil(Vector3 p)
    {
        if (!Live) return 0;
        double along = Along(p), behind = Age * Speed - along;
        return Presence(along) * Smooth(-10, 150, behind) * (1 - Smooth(990, 1750, behind));
    }

    /// <summary>Seconds until the wall reaches a point. Negative once it has.</summary>
    public double Due(Vector3 p) => Live && Along(p) > -2200 ? Along(p) / Speed - Age : double.PositiveInfinity;

    /// <summary>How loud the storm is at a point, from its wall to its trailing edge.</summary>
    public double Roar(Vector3 p)
    {
        if (!Live) return 0;
        double along = Along(p), behind = Age * Speed - along;
        return Presence(along) * (1 - Smooth(60, 1100, Max(-behind, behind - 1200)));
    }

    /// <summary>Wind added along the storm's path, in metres per second.</summary>
    public double Gust(Vector3 p)
    {
        if (!Live) return 0;
        double along = Along(p), age = Age - along / Speed;
        return Force * Presence(along) * (Smooth(0, Rise, age) - Smooth(0, Fall, age - Hold));
    }

    /// <summary>The integral of Gust in metres since the ride began.</summary>
    public double Travel(Vector3 p)
    {
        if (!_blows) return 0;
        double along = Along(p);
        return Force * Presence(along) * (Passes * (Hold + .5 * (Fall - Rise)) + Blown(Age - along / Speed));
    }

    /// <summary>Seconds of full gale that crossed a point during an interval that ends now.</summary>
    public double GaleSeconds(Vector3 p, double interval)
    {
        if (!_blows) return 0;
        double along = Along(p), age = Age - along / Speed;
        return Presence(along) * (Blown(age) - Blown(age - interval));
    }
}
