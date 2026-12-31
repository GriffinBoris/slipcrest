using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>A hole that throws hot water: how high in metres, how wide the water
/// leaves it, how many seconds lie between two outbreaks, how long one lasts and
/// when the first one comes.</summary>
internal readonly record struct Vent(Vector2 At, double High, double Wide, double Every, double Lasts, double First);

/// <summary>Water that flies past a point: which part of the air it fills and how fast
/// it goes in metres a second.</summary>
internal readonly record struct Jet(double Share, Vector3 Motion);

/// <summary>The geyser field below the volcano. An outbreak follows from the clock of
/// the ride alone, as the waves do, so all riders see and feel the same one.
/// `geyser.gdshader` draws the water by the same numbers.</summary>
internal static class Geyser
{
    // The great one, then those that only spit.
    internal static readonly Vent[] Vents =
    [
        new(new(-1052, 1095), 25, 1.7, 170, 17, 60),
        new(new(-1046, 1117), 2.6, .35, 17, 3.2, 4), new(new(-1016, 1084), 3.4, .4, 23, 4, 11), new(new(-1046, 974), 2.2, .3, 13, 2.6, 7), new(new(-1117, 984), 1.8, .3, 11, 2.4, 2)
    ];
    /// <summary>From when on it gives warning, in seconds before the outbreak.</summary>
    internal const double Warning = 26;
    private const double Reach = 9;
    // Mostly air: this part of the column is water where it leaves the ground.
    private const double Dense = .13;

    /// <summary>Seconds since the outbreak that is nearest in time, negative before it.</summary>
    internal static double Since(in Vent vent, double clock)
    {
        double lead = Min(Warning, .5 * vent.Every);
        return Mathf.PosMod(clock - vent.First + lead, vent.Every) - lead;
    }

    /// <summary>How hard it pushes, from 0 to 1: two short spurts, then the outbreak, which
    /// comes in surges and dies away.</summary>
    internal static double Push(in Vent vent, double since)
    {
        static double Spurt(double t, double lasts) => t > 0 && t < lasts ? Sin(PI * t / lasts) : 0;
        double main = Smooth(0, 1.4, since) * (1 - Smooth(.6 * vent.Lasts, vent.Lasts, since)) * (.93 + .07 * Sin(3.7 * since));
        return Max(main, Max(.34 * Spurt(since + 9.5, 1.8), .5 * Spurt(since + 4.6, 2)));
    }

    /// <summary>How much it boils and steams, from 0 to 1. This grows before an outbreak
    /// and lingers after it.</summary>
    internal static double Boil(in Vent vent, double since) =>
        Smooth(-Warning, -3, since) * (1 - Smooth(vent.Lasts, vent.Lasts + 14, since));

    /// <summary>What an ear hears of the field: how loud it bubbles and how loud it roars, both
    /// from 0 to 1, and which way the loudest vent lies.</summary>
    internal static (double Boil, double Roar, Vector2 Way) Heard(Vector2 ear, double clock)
    {
        double boil = 0, roar = 0;
        var way = Vector2.Zero;
        foreach (ref readonly var vent in Vents.AsSpan())
        {
            double far = ear.DistanceTo(vent.At), since = Since(vent, clock), size = Sqrt(vent.High / 25);
            boil = Max(boil, (.3 + .7 * Boil(vent, since)) * (1 - Smooth(6, 30 + 50 * size, far)));
            // Sound takes its time to come over.
            double loud = size * Push(vent, since - far / 340) * (1 - Smooth(15 * size, 420 * size, far));
            if (loud > roar) (roar, way) = (loud, vent.At - ear);
        }
        return (boil, roar, way);
    }

    /// <summary>The water that flies past a point. It slows as it climbs, so its column
    /// grows wider and thinner, and it drives outward whatever is not in the middle.</summary>
    internal static Jet At(Vector3 at, double clock)
    {
        foreach (ref readonly var vent in Vents.AsSpan())
        {
            double x = at.X - vent.At.X, z = at.Z - vent.At.Y, off = Sqrt(x * x + z * z);
            if (off > Reach) continue;
            double up = at.Y - Island.Height(vent.At.X, vent.At.Y), since = Since(vent, clock), most = 2 * 9.81 * vent.High;
            if (up < 0 || up > vent.High) return default;
            // What arrives here left the ground a moment ago.
            double left = Sqrt(most) * Push(vent, since - up / Sqrt(most)), here = left * left - 2 * 9.81 * up;
            if (here <= 0) return default;
            double speed = Sqrt(here), wide = vent.Wide * Sqrt(left / speed) + .07 * up, part = off / wide;
            double share = Dense * (vent.Wide * vent.Wide * left) / (wide * wide * speed) * Exp(-part * part);
            return new(share, new((float)(.14 * speed * x / wide), (float)speed, (float)(.14 * speed * z / wide)));
        }
        return default;
    }
}
