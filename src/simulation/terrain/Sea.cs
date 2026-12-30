using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>The tide and the waves around the island, in closed form, so every
/// rider and replica sees the same crest. shaders/surf.gdshaderinc repeats it.</summary>
internal static class Sea
{
    internal const double Range = .9;

    /// <summary>The line a high tide leaves behind with what washes ahead of it.
    /// Match HIGH_WATER in shaders/island.gdshaderinc.</summary>
    internal const double High = Range + .2;

    internal static double Tide(double seconds) => Range * Sin(seconds % Swell.Period * (Tau / Swell.Period));

    /// <summary>How high the sea stood lately. Sand dries slower than water leaves.</summary>
    internal static double Mark(double seconds) => Max(Tide(seconds), Tide(seconds - 45));

    /// <summary>The biggest wave of a set in metres, from the share of the swell
    /// that arrives. A creek or a flooded hollow behind the beach lies calm.</summary>
    private static double Sets(double inland, double share) =>
        2.2 * share * Sqrt(Sqrt(share)) * (1 - Smooth(20, 110, inland));

    /// <summary>The level of the sea over a bed at height h. Waves bend toward the
    /// shore because their phase follows the distance to it. Spill is the share of
    /// white water, from 0 to 1.</summary>
    internal static double Elevation(double x, double z, double h, double inland, double share, double seconds, out double spill)
    {
        double t = seconds % Swell.Period * (Tau / Swell.Period), tide = Tide(seconds), height = Sets(inland, share);
        double level = tide + .009 * Sin(.61 * x + 1.18 * z - 328 * t) + .005 * Sin(-1.2 * x + 2.3 * z - 446 * t);
        spill = 0;
        return height > .01 ? level + Swell.Level(-inland, .6 * x + .8 * z, tide - h, height, seconds, out spill) : level;
    }
}
