#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class ChaseRamp : TestSurface
{
    public override double @base(double _x, double z)
    {
        return .63 * z;
    }

    public override Vector2 sheet(double _x, double _z)
    {
        return new Vector2(0.0f, .77f);
    }
}
