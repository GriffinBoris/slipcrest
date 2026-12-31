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

    /// <summary>What a storm adds to the swell, from 0 to 1. The weather will say.</summary>
    internal static double Storm(double seconds) => 0;

    /// <summary>The biggest wave of a set in metres, from the share of the swell
    /// that arrives. A creek or a flooded hollow behind the beach lies calm.</summary>
    internal static double Sets(in Shore shore, double storm) =>
        6 * shore.Share * shore.Share * (1 + storm / 3) * (1 - Smooth(20, 110, shore.Inland));

    /// <summary>The sea over a bed at height h. Waves bend toward the shore because
    /// their phase follows the distance to it. The level includes the tide.</summary>
    internal static Swell At(double x, double z, double h, in Shore shore, double seconds)
    {
        double t = seconds % Swell.Period * (Tau / Swell.Period), tide = Tide(seconds), height = Sets(shore, Storm(seconds));
        double level = tide + .009 * Sin(.61 * x + 1.18 * z - 328 * t) + .005 * Sin(-1.2 * x + 2.3 * z - 446 * t);
        if (height <= .01) return new(level, 0, 0, 0);
        var swell = Swell.At(-shore.Inland, .6 * x + .8 * z, Still(tide, h, shore), height, seconds);
        return swell with { Level = swell.Level + level };
    }

    /// <summary>The lip of a curling wave over the same place.</summary>
    internal static Lip Lip(double x, double z, double h, in Shore shore, double seconds)
    {
        double tide = Tide(seconds);
        var lip = Swell.Thrown(-shore.Inland, .6 * x + .8 * z, Still(tide, h, shore), Sets(shore, Storm(seconds)), seconds);
        return lip with { Level = lip.Level + tide };
    }

    private static Shoal Still(double tide, double h, in Shore shore) => new(tide - h, tide - shore.Sill, tide - shore.Pass, shore.Shelf);
}
