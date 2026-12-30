using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>Water over the evolving bed and what it makes of the ground. All
/// distances in metres. Use contact height, including each rider's ruts.</summary>
public readonly record struct Wash(double Mud, double Depth)
{
    /// <summary>The height of the free surface.</summary>
    public double Surface { get; init; }
    /// <summary>Metres per second along X and Z.</summary>
    public Vector2 Flow { get; init; }
    /// <summary>How wet the ground is, from 0 to 1.</summary>
    public double Moisture { get; init; }
    /// <summary>Wet sand that carries a tire, and the grip that wet rock takes away.</summary>
    public double Beach { get; init; }
    public double Slick { get; init; }
}

/// <summary>The one source of water for wheels, bodies, sand, effects and sound.
/// Rain and floods belong here too: raise the level or the moisture and
/// everything else follows.</summary>
internal static class Water
{
    private const double Dry = double.NegativeInfinity;

    /// <summary>The highest water that stands over a point, or minus infinity.</summary>
    internal static double Level(double x, double z, double seconds)
    {
        double pool = Island.Standing(x, z), bed = Island.Height(x, z), level = pool > -60 ? pool : Dry;
        // Low ground far behind the coast has no way in for the sea.
        if (bed > 4) return level;
        var shore = Island.Shore(x, z);
        return shore.X > 400 ? level : Max(level, Sea.Elevation(x, z, bed, shore.X, shore.Y, seconds, out _));
    }

    internal static Wash At(double x, double z, double bed, double seconds)
    {
        if (!Island.Soggy(x, z)) return default;
        double level = Level(x, z, seconds), depth = Max(0, level - bed);
        double wet = Island.Moisture(x, z);
        if (level > Dry)
        {
            double mark = Island.Standing(x, z) > -60 ? level : Max(level, Sea.Mark(seconds));
            wet = Max(wet, 1 - Smooth(.12, .85, bed - mark));
        }
        if (wet <= 0) return default;
        var soil = Island.Ground(x, z);
        return new(soil.Clay * Smooth(.55, 1, wet), depth)
        {
            Surface = level,
            Flow = depth > 0 ? Island.Flow(x, z) : default,
            Moisture = wet,
            Beach = soil.Packs * Smooth(.25, .85, wet),
            Slick = soil.Slip * Smooth(.3, .9, wet)
        };
    }

    /// <summary>How fast the water comes up under something that moves across it.</summary>
    internal static double Rise(double x, double z, double vx, double vz, double seconds)
    {
        const double ahead = .04;
        double here = Level(x, z, seconds), there = Level(x + vx * ahead, z + vz * ahead, seconds + ahead);
        return double.IsFinite(here) && double.IsFinite(there) ? (there - here) / ahead : 0;
    }
}
