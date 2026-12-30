using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;

namespace Slipcrest.Runtime;

/// <summary>Dune sand on a level bed, loose here and wind-packed there like
/// everywhere on the island. Four small dunes can stand across it, with a long
/// back that ends in a lip and a short steep face.</summary>
public partial class DuneLane : TestSurface
{
    public double Tall { get; set; }

    public override double @base(double x, double z)
    {
        double along = (z - 40) % 100;
        if (Tall == 0 || z < 40 || z > 430 || along > 42) return 0;
        double back = along / 26;
        return Tall * (back < 1 ? back * back * (1.8 - .8 * back) : .5 + .5 * Cos(PI * (along - 26) / 16));
    }

    public override Vector2 sheet(double x, double z)
    {
        var swell = TerrainField.Swell(x, z);
        double zone = TerrainField.Drift(x, z);
        return new(swell.X, (float)Simulation.MathEx.Mix(swell.Y, zone > 0 ? .995 : .08, .69 * Abs(zone)));
    }
}
