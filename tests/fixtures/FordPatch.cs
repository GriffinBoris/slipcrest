using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;

namespace Slipcrest.Runtime;

/// <summary>Level bed at a known depth in the actual wash. Keep the normal
/// wheel contacts, ruts, particle settling and tread profiles active.</summary>
public partial class FordPatch : TestSurface
{
    public double Depth { get; set; }
    public double Roughness { get; set; } = .63;

    public override double @base(double x, double z) => Simulation.Terrain.Wash.Level - Depth;
    public override Vector2 sheet(double x, double z) => new(0, (float)Roughness);

    public static Vector3 Immersion(double hub, double depth, double tilt, bool bike)
    {
        var wet = WheelImmersion.Measure(depth, Wash.Level + hub, .36, .18, bike, tilt);
        return new((float)wet.Height, (float)wet.Volume, (float)wet.Buoyancy);
    }

    public static Vector3 Pressure(Vector3 velocity, double drift, double transit)
    {
        var wet = WheelImmersion.Measure(.6, Wash.Level + .2, .36, .18, true)
            .InWake(.16, .18, .18, drift, transit);
        var push = wet.Push(new(.2, .15, .75), velocity.Z, velocity.X, -velocity.Y, velocity.Z, 1000);
        return new((float)push.Across, (float)Max(0, push.Lift - push.Damping * velocity.Y), (float)push.Along);
    }
}
