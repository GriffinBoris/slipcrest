#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class HillDriveHill : TestSurface
{
    public double grade = .38;
    public double loose = .83;

    public override double @base(double _x, double z)
    {
        return z * grade;
    }

    public override Vector2 sheet(double _x, double _z)
    {
        return new Vector2(0.0f, (float)loose);
    }
}
