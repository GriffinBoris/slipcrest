#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class PowerTurnBasin : TestSurface
{
    public override double @base(double _x, double _z)
    {
        return 0.0;
    }

    public override Vector2 sheet(double _x, double _z)
    {
        return new Vector2(0.0f, .74f);
    }
}
