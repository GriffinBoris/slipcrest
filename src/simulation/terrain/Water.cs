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
    /// <summary>How much faster it goes one metre higher up, in breaking waves.</summary>
    public Vector2 Shear { get; init; }
    /// <summary>How wet the ground is, from 0 to 1.</summary>
    public double Moisture { get; init; }
    /// <summary>How far down the mud goes until the ground below it carries. A damp
    /// patch is only greasy on top.</summary>
    public double Bottom => Mix(.05, .24, Smooth(.4, 1, Mud));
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
        double pool = Island.Standing(x, z);
        return Max(pool > -60 ? pool : Dry, Tides(x, z, seconds).Level);
    }

    /// <summary>How high it stands without its waves, or in the trough of one.</summary>
    internal static double Calm(double x, double z, double seconds) => Min(Level(x, z, seconds), Max(Island.Standing(x, z), Sea.Tide(seconds)));

    // The sea. Low ground far behind the coast has no way in for it.
    private static Swell Tides(double x, double z, double seconds)
    {
        double bed = Island.Height(x, z);
        if (bed > 4 || Island.Shore(x, z) is not { Inland: < 400 } shore) return new(Dry, 0, 0, 0);
        return Sea.At(x, z, bed, shore, seconds);
    }

    internal static Wash At(double x, double z, double bed, double seconds)
    {
        if (!Island.Soggy(x, z)) return default;
        var sea = Tides(x, z, seconds);
        double pool = Island.Standing(x, z), level = Max(sea.Level, pool > -60 ? pool : Dry), depth = Max(0, level - bed);
        double wet = Island.Moisture(x, z);
        if (level > Dry)
        {
            double mark = pool > -60 ? level : Max(level, Sea.Mark(seconds));
            wet = Max(wet, 1 - Smooth(.12, .85, bed - mark));
        }
        if (wet <= 0) return default;
        var soil = Island.Ground(x, z);
        var ashore = depth > 0 && sea.Level == level ? Island.Ashore(x, z) : default;
        return new(soil.Clay * Smooth(.55, 1, wet), depth)
        {
            Surface = level,
            Flow = depth > 0 ? Island.Flow(x, z) + ashore * (float)sea.Carry : default,
            Shear = ashore * (float)sea.Shear,
            Moisture = wet,
            Beach = soil.Packs * Smooth(.25, .85, wet),
            Slick = soil.Slip * Smooth(.3, .9, wet)
        };
    }

    /// <summary>Water that a curling wave throws over a place.</summary>
    internal static Lip Lip(double x, double z, double seconds) =>
        Island.Shore(x, z) is { Shelf: >= .02 } shore ? Sea.Lip(x, z, Island.Height(x, z), shore, seconds) : default;

    /// <summary>How the water at the surface moves and which way that surface faces. A
    /// steep front is not water that shoots up. It goes with the flow and strikes along
    /// its own face.</summary>
    internal static (Vector3 Motion, Vector3 Face) Surface(double x, double z, in Wash wash, double seconds)
    {
        const double ahead = .04, span = .4;
        double level = wash.Surface;
        double Climb(double dx, double dz, double dt) =>
            Level(x + dx, z + dz, seconds + dt) is var there && double.IsFinite(there) ? there - level : 0;
        var flow = wash.Flow;
        return (new(flow.X, (float)(Climb(flow.X * ahead, flow.Y * ahead, ahead) / ahead), flow.Y),
            new Vector3((float)-Climb(span, 0, 0), (float)span, (float)-Climb(0, span, 0)).Normalized());
    }
}
