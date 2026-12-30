using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>The sea along Kestrel Coast. It tells Swell where the shore runs and how
/// high the sets are on each stretch of it. surf.gdshaderinc repeats this.</summary>
internal static class Surf
{
    // Long swell from the open sea breaks waist high along most of the coast, at
    // 1.6 m on Kestrel Beach and at 2.2 m below Whaleback Dunes.
    private static double Sets(double x) => .8 + .8 * Bump((x - 60) / 420) + 1.4 * Bump((x + 1180) / 480);
    private static double Bump(double u) => Exp(-u * u);

    // Fronts follow the beach close to it and straighten out at sea.
    private static double Run(double x, double z)
    {
        double a = x * (Tau / 16368), far = -2580 - z, u = Max(0, far) / 600;
        return far + (121 * Sin(5 * a) - 45 * Sin(12 * a) + 18 * Sin(24 * a) + 7 * Sin(53 * a)) / (1 + u * u);
    }

    internal static double Elevation(double x, double z, double h, double inland, double seconds) =>
        Elevation(x, z, h, inland, seconds, out _);

    private static double Elevation(double x, double z, double h, double inland, double seconds, out double spill)
    {
        double t = seconds % Swell.Period * (Tau / Swell.Period);
        double lee = .009 * Sin(.61 * x + 1.18 * z - 328 * t) + .005 * Sin(-1.2 * x + 2.3 * z - 446 * t);
        spill = 0;
        double open = 1 - Smooth(5, 64, inland);
        if (open <= 0) return lee;
        // Rocks take their share, and little of the swell finds its way up an inlet.
        double height = Sets(x) * Coast.Exposure(x, z).Y * open;
        return height <= .01 ? lee : lee + Swell.Level(Run(x, z), x, -h, height, seconds, out spill);
    }

    internal static double Waterline(double x, double z, double seconds, bool flooded)
    {
        if (z < Coast.Blend) return Level(x, z, seconds);
        return flooded && Wash.Contains(x, z) ? Wash.Level : double.NegativeInfinity;
    }

    // How fast the water comes up under something that moves across the waves.
    internal static double Rise(double x, double z, double vx, double vz, double seconds)
    {
        const double ahead = .04;
        return (Level(x + vx * ahead, z + vz * ahead, seconds + ahead) - Level(x, z, seconds)) / ahead;
    }

    internal static double Level(double x, double z, double seconds) =>
        Elevation(x, z, Coast.Height(x, z), Coast.Sample(x, z).Y, seconds);

    /// <summary>White water at a place, from 0 to 1, for whoever makes it heard.</summary>
    internal static double Spill(double x, double z, double seconds)
    {
        Elevation(x, z, Coast.Height(x, z), Coast.Sample(x, z).Y, seconds, out double spill);
        return spill;
    }
}
