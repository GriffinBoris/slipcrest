using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>
/// A dust storm that forms over the sea or the dunes, wanders across the
/// island with a bowed wall and falls apart again. The next one comes from
/// somewhere else and goes another way. Everything it does at a point follows from when its wall
/// gets there, and that from the clock and the seed of the ride, so every rider
/// and replica meets it at the same place. shaders/storm.gdshaderinc repeats
/// these curves.
/// </summary>
public readonly record struct StormFront
{
    public const double Speed = 23, Force = 14, Period = 480;
    // Metres from where it forms to where the last of it settles, the depth of
    // the dust behind the wall and how far its track swings to either side.
    private const double Track = 3400, Depth = 1250, Sway = 180;
    // Seconds for the gale to rise, hold and fall as it passes one point.
    private const double Rise = 8, Hold = 34, Fall = 20;
    // The storms leave the mountains to their right: the middle of the massif, how
    // far off they are aimed at least and how near their middle may pass.
    private const double MassifX = -1250, MassifZ = -250, Berth = 1100, Clearance = 1000;
    // The trade wind blows from the north and a little east. It has laid the dunes.
    internal const double X = -.287, Z = .958;
    public static readonly Vector3 Downwind = new((float)X, 0, (float)Z), Crosswind = new((float)Z, 0, (float)-X);

    /// <summary>Which storm of the ride it is, from one. Before the first there is none.</summary>
    public int Pass { get; private init; }
    /// <summary>Which way it goes, in the plane.</summary>
    public Vector3 Path { get; private init; }
    /// <summary>The middle of its track, measured to the left of the path, and half its width.</summary>
    public double Centre { get; private init; }
    public double Width { get; private init; }
    /// <summary>How far along the path it forms, and the phase of its curves.</summary>
    public double Birth { get; private init; }
    public double Phase { get; private init; }
    internal double Start { get; private init; }
    private double Now { get; init; }

    private static double First(long seed) => 90 + (double)(seed % 60);
    internal static int PassAt(double seconds, long seed) => 1 + (int)Floor((seconds - First(seed)) / Period);

    public static StormFront At(double seconds, long seed) => Make(PassAt(seconds, seed), seed) with { Now = seconds };

    internal static StormFront Make(int pass, long seed)
    {
        ulong state = (ulong)seed * 0x9E3779B97F4A7C15 ^ (ulong)pass * 0xD1B54A32D192ED03;
        double Next()
        {
            state += 0x9E3779B97F4A7C15;
            ulong z = (state ^ state >> 30) * 0xBF58476D1CE4E5B9;
            z = (z ^ z >> 27) * 0x94D049BB133111EB;
            return (z >> 11) * (1.0 / (1UL << 53));
        }
        // It is aimed at a spot beside the massif, from the northern sea round by the
        // dunes to the canyons, so that every part of the lowlands gets its share.
        double bearing = -.785 + 2.53 * Next(), off = Berth + 3000 * Next(), width = 750 + 550 * Next();
        double x = MassifX + off * Cos(bearing), z = MassifZ + off * Sin(bearing);
        // Round the trade wind, turned away as far as it takes to stay off the massif.
        double wind = Atan2(Z, X);
        double heading = Min(wind + .785, Max(wind - .611 + 1.222 * Next(), bearing + Asin(Clearance / off)));
        double run = 1000 + 1300 * Next();
        x -= run * Cos(heading); z -= run * Sin(heading);
        var path = new Vector3((float)Cos(heading), 0, (float)Sin(heading));
        double birth = x * path.X + z * path.Z, phase = .2 + 6 * Next();
        double centre = x * path.Z - z * path.X - Sway * Sin(birth * .0013 + phase);
        return new()
        {
            Pass = pass, Path = path, Centre = centre, Width = width, Birth = birth,
            Phase = phase, Start = First(seed) + (pass - 1) * Period
        };
    }

    /// <summary>Metres its wall has come along the path.</summary>
    public double Front => Birth + (Now - Start) * Speed;
    // Whether any of its dust is in the air.
    public bool Live => Pass > 0 && Now - Start < (Track + Depth) / Speed;

    // The place of a point in the storm: along its path and off the middle of the track.
    private (double Along, double Aside) Place(Vector3 p)
    {
        double along = p.X * Path.X + p.Z * Path.Z;
        return (along, p.X * Path.Z - p.Z * Path.X - Centre - Sway * Sin(along * .0013 + Phase));
    }

    /// <summary>One where this storm will pass, down to zero six hundred metres beside its ground.</summary>
    internal double Reach(double x, double z)
    {
        if (Pass <= 0) return 0;
        var (along, aside) = Place(new((float)x, 0, (float)z));
        return Smooth(-600, 0, along - Birth) * (1 - Smooth(Track, Track + 600, along - Birth)) * (1 - Smooth(0, 600, Abs(aside) - Width));
    }

    // How far the wall hangs back to both sides, with a few bays and noses.
    private double Sag(double aside)
    {
        double side = Min(1.5, Abs(aside) / Width);
        return 230 * side * side + 42 * Sin(aside * .0057 + Phase) + 18 * Sin(aside * .0134 + 2.3 * Phase);
    }

    private double Growth(double along) => Smooth(0, 700, along - Birth) * (1 - Smooth(Track - 900, Track, along - Birth));
    private double Presence(double along, double aside) => Growth(along) * (1 - Smooth(.55, 1, Abs(aside) / Width));

    /// <summary>A point of the storm on the map, off the middle and behind the wall.</summary>
    public Vector2 Point(double aside, double behind)
    {
        double along = Front - Sag(aside) - behind;
        double across = Centre + aside + Sway * Sin(along * .0013 + Phase);
        return new((float)(Path.X * along + Path.Z * across), (float)(Path.Z * along - Path.X * across));
    }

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
        var (along, aside) = Place(p);
        double behind = Front - Sag(aside) - along;
        return Presence(along, aside) * Smooth(-60, 190, behind) * (1 - Smooth(560, Depth, behind));
    }

    /// <summary>Seconds until the wall reaches a point. Negative once it has, infinite if it never will.</summary>
    public double Due(Vector3 p)
    {
        if (!Live) return double.PositiveInfinity;
        var (along, aside) = Place(p);
        return Presence(along, aside) > .2 ? (along + Sag(aside) - Front) / Speed : double.PositiveInfinity;
    }

    /// <summary>How loud the storm is at a point, all around it.</summary>
    public double Roar(Vector3 p)
    {
        if (!Live) return 0;
        var (along, aside) = Place(p);
        double behind = Front - Sag(aside) - along;
        double away = Max(Max(-behind, behind - 700), Abs(aside) - .7 * Width);
        // A storm that has just formed has not come 350 m yet, so its wall is the limit.
        return Growth(Min(Front, Max(along, Birth + 350))) * (1 - Smooth(60, 1100, away));
    }

    /// <summary>Wind added along its path, in metres per second.</summary>
    public double Gust(Vector3 p)
    {
        if (!Live) return 0;
        var (along, aside) = Place(p);
        double age = (Front - Sag(aside) - along) / Speed;
        return Force * Presence(along, aside) * (Smooth(0, Rise, age) - Smooth(0, Fall, age - Hold));
    }

    /// <summary>The integral of Gust in metres since this storm formed.</summary>
    public double Travel(Vector3 p)
    {
        if (Pass <= 0) return 0;
        var (along, aside) = Place(p);
        return Force * Presence(along, aside) * Blown((Front - Sag(aside) - along) / Speed);
    }

    /// <summary>How much of the sand that it can move at a point this storm has carried away by
    /// now, from none to one. Its wind reaches farther than its dust.</summary>
    internal double Carried(Vector2 p, double seconds)
    {
        var (along, aside) = Place(new(p.X, 0, p.Y));
        double way = along - Birth, age = ((seconds - Start) * Speed - way - Sag(aside)) / Speed;
        // None where it forms, for there it would not begin from nothing.
        return Smooth(100, 500, way) * (1 - Smooth(Track, Track + 600, way)) * (1 - Smooth(0, 600, Abs(aside) - Width))
            * Blown(age) / (Hold + .5 * (Fall - Rise));
    }

    /// <summary>Seconds of full gale from all storms that crossed a point during an
    /// interval that ends now, and the way they blew.</summary>
    public static (double Seconds, Vector3 Path) Gale(double seconds, long seed, Vector3 p, double interval)
    {
        double sum = 0;
        var path = Vector3.Zero;
        for (int pass = Max(1, PassAt(seconds - interval, seed)); pass <= PassAt(seconds, seed); pass++)
        {
            var storm = Make(pass, seed) with { Now = seconds };
            var (along, aside) = storm.Place(p);
            double presence = storm.Presence(along, aside);
            if (presence <= 0) continue;
            double age = (storm.Front - storm.Sag(aside) - along) / Speed;
            double blown = presence * (Blown(age) - Blown(age - interval));
            sum += blown;
            path += storm.Path * (float)blown;
        }
        return (sum, sum > 0 ? path.Normalized() : Downwind);
    }
}
