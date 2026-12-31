using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Runtime;

/// <summary>A level clay bed below still water, or above it with a negative
/// depth. The pool ends 400 m from the origin and can be a channel across Z. Keep the normal wheel contacts,
/// ruts, particle settling and tread profiles active. Slope tilts all of it down
/// along X like the face of a wave, and Beach lets the bed rise from the origin on.
/// Without its clay the bed is sand that packs firm when it is wet, as on a beach.</summary>
public partial class FordPatch : TestSurface
{
    public double Depth { get; set; }
    public double Roughness { get; set; } = .63;
    public Vector2 Current { get; set; }
    public double Reach { get; set; } = 400;
    public double Level => 9;
    public double Slope { get; set; }
    public double Beach { get; set; }
    public double Clay { get; set; } = 1;

    public override double @base(double x, double z) => Level - Slope * x - Depth + Beach * Max(0, x);
    internal override Vector3 face(double x, double z) => new Vector3((float)Slope, 1, 0).Normalized();
    public override Vector2 sheet(double x, double z) => new(0, (float)Roughness);

    // The same firm layer everywhere, so that a ride only feels the water.
    public override Vector2 profile(double x, double z, double fresh) => new((float)(.054 + .16 * fresh), .5f);

    // The rule of Water.At for ground of clay and sand.
    internal override Wash water(double x, double z, double bed)
    {
        double level = Level - Slope * x, wet = 1 - Smooth(.12, .85, bed - level);
        if (wet <= 0 || Abs(x) > 400 || Abs(z) > Reach) return default;
        return new(Clay * Smooth(.55, 1, wet), Max(0, level - bed))
        {
            Surface = level, Moisture = wet, Flow = Current, Beach = (1 - Clay) * Smooth(.25, .85, wet)
        };
    }

    public static Vector3 Immersion(double hub, double depth, double tilt, bool bike)
    {
        var wet = WheelImmersion.Measure(depth, hub, .36, .18, bike, tilt);
        return new((float)wet.Height, (float)wet.Volume, (float)wet.Buoyancy);
    }

    public static Vector3 Pressure(Vector3 velocity, double drift, double transit)
    {
        var wet = WheelImmersion.Measure(.6, .2, .36, .18, true)
            .InWake(.16, .18, .18, drift, transit);
        var push = wet.Push(velocity.Z, velocity.X, -velocity.Y);
        return new((float)push.Across, (float)Max(0, push.Lift - push.Damping * velocity.Y), (float)(-Sign(velocity.Z) * push.Heap));
    }
}
