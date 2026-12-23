#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class AvalanchePad : TestSurface
{
    public override double @base(double _x, double _z)
    {
        return .0;
    }

    public override Vector2 sheet(double _x, double _z)
    {
        return new Vector2(.0f, .88f);
    }

    public override Vector2 profile(double _x, double _z, double _fresh_value)
    {
        return new Vector2(.15f, .0f);
    }
}
