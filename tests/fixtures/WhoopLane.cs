#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class WhoopLane : TestSurface
{
    public double tall = 0;
    public double spacing = 7;
    public double loose = .4;

    public override double @base(double _x, double _z)
    {
        return 0.0;
    }

    // The first crest rises after a level run-in, so every ride meets it settled.
    public override Vector2 sheet(double _x, double z)
    {
        double wave = z > 0 ? .5 * tall * (1 - System.Math.Cos(System.Math.Tau * z / spacing)) : 0;
        return new Vector2((float)wave, (float)loose);
    }
}
