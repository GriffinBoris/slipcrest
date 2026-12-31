using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Runtime;

/// <summary>Level clay just above the water up to From, then other ground without a
/// step: dry sand as loose as Loose says, or firm dirt. Over is how many metres one
/// takes to pass into the other.</summary>
public partial class ShorePatch : TestSurface
{
    public double From { get; set; }
    public double Over { get; set; } = 3;
    public double Loose { get; set; } = .6;
    public double Level => 9;

    private double Ashore(double x) => Smooth(0, Over, x - From);

    public override double @base(double x, double z) => Level + .05;
    public override Vector2 sheet(double x, double z) => new(0, (float)Mix(.63, Loose, Ashore(x)));
    public override Vector2 profile(double x, double z, double fresh) => new((float)(.054 + .16 * fresh), .5f);

    internal override Wash water(double x, double z, double bed)
    {
        double wet = (1 - Smooth(.12, .85, bed - Level)) * (1 - Ashore(x));
        return wet <= 0 ? default : new(Smooth(.55, 1, wet), Max(0, Level - bed)) { Surface = Level, Moisture = wet };
    }
}
