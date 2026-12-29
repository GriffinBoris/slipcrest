using Godot;

namespace Slipcrest.Runtime;

/// <summary>Level bed at a known depth in the actual wash. Keep the normal
/// wheel contacts, ruts, particle settling and tread profiles active.</summary>
public partial class FordPatch : TestSurface
{
    public double Depth { get; set; }
    public double Roughness { get; set; } = .63;

    public override double @base(double x, double z) => Simulation.Terrain.Wash.Level - Depth;
    public override Vector2 sheet(double x, double z) => new(0, (float)Roughness);
}
