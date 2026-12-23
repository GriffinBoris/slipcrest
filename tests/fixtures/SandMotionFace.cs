#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class SandMotionFace : TestSurface
{
    public double grade = .59;

    public override double @base(double _x, double z)
    {
        return -grade * z;
    }

    public override Vector2 sheet(double _x, double _z)
    {
        return new Vector2(0.0f, .94f);
    }
}
