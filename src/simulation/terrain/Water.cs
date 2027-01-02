using Godot;
using Slipcrest.Simulation.Weather;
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
/// Floods belong here too: raise the level and everything else follows.</summary>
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

    /// <summary>The water over a bed that lies so far below the ground that nobody has ridden on.</summary>
    internal static Wash At(double x, double z, double bed, double rut, double seconds, Rain rain)
    {
        bool fallen = rain.Fallen(x, z);
        double wet = 0, level = Dry, depth = 0;
        Vector2 flow = default, shear = default;
        if (Island.Soggy(x, z))
        {
            var sea = Tides(x, z, seconds);
            double pool = Island.Standing(x, z);
            level = Max(sea.Level, pool > -60 ? pool : Dry);
            depth = Max(0, level - bed);
            wet = Island.Moisture(x, z);
            if (level > Dry)
            {
                double mark = pool > -60 ? level : Max(level, Sea.Mark(seconds));
                wet = Max(wet, 1 - Smooth(.12, .85, bed - mark));
            }
            var ashore = depth > 0 && sea.Level == level ? Island.Ashore(x, z) : default;
            if (depth > 0) flow = Island.Flow(x, z) + ashore * (float)sea.Carry;
            shear = ashore * (float)sea.Shear;
        }
        if (wet <= 0 && !fallen) return default;
        var soil = Island.Ground(x, z);
        double mud = soil.Clay * Smooth(.55, 1, wet), damp = 0;
        if (fallen && Shower.Wets(rain.Kept(x, z, soil.Dries)) is > 0 and var rained)
        {
            double fresh = Churned(x, z, soil, rained, out double bare);
            mud += fresh - mud * fresh;
            damp = rained * soil.Holds;
            if (depth == 0 && Puddle(x, z, rut, rained * Mix(soil.Pools, 1, bare)) is > 0 and var puddle) (level, depth) = (bed + puddle, puddle);
        }
        double soaked = wet + damp - wet * damp;
        return new(mud, depth)
        {
            Surface = level,
            Flow = flow,
            Shear = shear,
            Moisture = soaked,
            Beach = soil.Packs * Smooth(.25, .85, soaked),
            Slick = soil.Slip * Smooth(.3, .9, Max(wet, damp))
        };
    }

    /// <summary>What rain alone has turned to mud at some second.</summary>
    internal static double Churned(double x, double z, double seconds, Rain rain)
    {
        var soil = Island.Ground(x, z);
        return soil.Clay > 0 ? Churned(x, z, soil, Shower.Wets(rain.Kept(x, z, soil.Dries, seconds)), out _) : 0;
    }

    // Where traffic has worn off what grows there, the bare earth turns to mud. Whole turf stays firm.
    private static double Churned(double x, double z, in Mixture soil, double rained, out double bare)
    {
        bare = Island.Wear(x, z) * Smooth(0, .3, soil.Clay);
        return Mix(soil.Clay, 1, bare) * Smooth(.6, 1, rained * Mix(soil.Holds, Mixture.Of(Soil.Mud).Holds, bare));
    }

    // Rain fills ruts almost to the brim, and the hollows of flat ground that are too shallow for
    // the survey. They dry from the edge. shaders/rain.gdshaderinc draws the same ones.
    private static double Puddle(double x, double z, double rut, double full)
    {
        if (full < .01) return 0;
        double hollow = .55 * Noise(.23 * x, .23 * z) + .28 * Noise(.61 * x + 17, .61 * z + 17) + .17 * Noise(1.7 * x + 31, 1.7 * z + 31);
        double depth = Max(rut + .08 - .11 / Min(1, full), .16 * (hollow - 1 + .38 * full));
        return depth > 0 ? Max(0, depth - .9 * Max(0, Island.Slope(x, z) - .05)) : 0;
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
