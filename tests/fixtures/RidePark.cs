using Godot;
using static System.Math;

namespace Slipcrest.Runtime;

/// <summary>A lane with one obstacle: a hill that rises along it or across it, waves,
/// or a bank with a rounded foot that stands across the way like the wall of a pit.</summary>
public partial class RidePark : TestSurface
{
    public double Loose { get; set; } = .6;
    /// <summary>Rise for each metre along the lane and to its left.</summary>
    public double Up { get; set; }
    public double Aside { get; set; }
    /// <summary>Height and length of the waves behind the origin.</summary>
    public double Tall { get; set; }
    public double Spacing { get; set; } = 7;
    /// <summary>Slope and height of the bank at the origin, and the length of its foot.</summary>
    public double Bank { get; set; }
    public double High { get; set; } = 3;
    public double Foot { get; set; } = 1;

    public override double @base(double x, double z) => Up * z + Aside * x + Rise(z);

    private double Rise(double z)
    {
        if (Bank <= 0 || z <= 0) return 0;
        double foot = z < Foot ? .5 * Bank * z * z / Foot : Bank * (z - .5 * Foot);
        return High * (1 - Exp(-foot / High * (1 + foot / High)));
    }

    public override Vector2 sheet(double x, double z) =>
        new((float)(z > 0 ? .5 * Tall * (1 - Cos(Tau * z / Spacing)) : 0), (float)Loose);
}
