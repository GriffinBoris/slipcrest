#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class ReliefLane : TestSurface
{
    public override double @base(double _x, double _z)
    {
        return 0.0;
    }

    public override Vector2 sheet(double x, double z)
    {
        return new Vector2((float)wind_bed(x, z), .7f);
    }
}
