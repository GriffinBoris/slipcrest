#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class StrataPatch : TestSurface
{
    public double moisture = 1.0;
    public double grade = .0;

    public override double @base(double _x, double z)
    {
        return -grade * z;
    }

    public override Vector2 sheet(double _x, double _z)
    {
        return new Vector2(0.0f, .85f);
    }

    public override Vector2 profile(double _x, double _z, double _fresh_value)
    {
        return new Vector2(.15f, (float)moisture);
    }
}
