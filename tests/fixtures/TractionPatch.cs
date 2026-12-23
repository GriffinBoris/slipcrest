#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class TractionPatch : TestSurface
{
    public double soft = .56;

    public override double @base(double _x, double _z)
    {
        return 0.0;
    }

    public override Vector2 sheet(double _x, double _z)
    {
        return new Vector2(0.0f, (float)soft);
    }
}
