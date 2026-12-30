#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class ContactDepthLane : TestSurface
{
    public bool surveyed = true;

    public override double @base(double _x, double _z)
    {
        return 0.0;
    }

    public override Vector2 sheet(double x, double z)
    {
        return new Vector2((float)(surveyed ? Simulation.Terrain.TerrainField.Lift(x, z, 8.0, .79, 0.0, 0.0) : 0.0), .27f);
    }
}
