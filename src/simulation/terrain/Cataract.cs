using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>Water that falls over an edge. Course is how it gets there, down to the edge
/// itself: the middle of the stream and the height of its surface. Out is the way it leaves,
/// Half its width there, Foot where it lands, Pace how fast it runs over and Flow how many
/// cubic metres cross a metre of the edge in a second.</summary>
internal sealed record Edge(Vector3[] Course, Vector2 Out, double Half, double Foot, double Pace, double Flow)
{
    internal Vector3 Lip => Course[^1];

    /// <summary>Seconds that the water is in the air.</summary>
    internal double Falls => Sqrt(2 * (Lip.Y - Foot) / 9.81);
}

/// <summary>Where the Fern River falls into its gorge. It never stops, and only its surges
/// follow the clock of the ride, so everybody feels the same ones. FallingWater draws it by
/// the same numbers.</summary>
internal static class Cataract
{
    // The river, then the veil that a small arm of it lets down over the mouth of the cave.
    internal static readonly Edge[] Edges =
    [
        new([new(-793.5f, 102.9f, -253), new(-788.6f, 101.4f, -261.6f), new(-785, 100.4f, -270)], new(.8f, -.6f), 4.3, 77, 5, 1.1),
        new([new(-794.6f, 102.6f, -256), new(-793.6f, 101.6f, -265), new(-795.8f, 101.3f, -272), new(-798.8f, 101.05f, -278), new(-799.2f, 100.85f, -284), new(-796.8f, 100.7f, -289), new(-792.1f, 100.6f, -291.2f)], new(1, 0), 1.6, 77.8, 2.8, .06)
    ];

    /// <summary>The river comes over in surges: how much, against the mean, left at this moment.</summary>
    private static double Surge(double clock) => 1 + .16 * Sin(1.9 * clock) + .1 * Sin(4.3 * clock + 1);

    /// <summary>The water that flies past a point. It speeds up as it falls and takes in air,
    /// so the sheet grows thicker while there is less and less water in it.</summary>
    internal static Jet At(Vector3 at, double clock)
    {
        foreach (var edge in Edges)
        {
            double x = at.X - edge.Lip.X, z = at.Z - edge.Lip.Z, down = edge.Lip.Y - at.Y;
            if (down <= 0 || at.Y < edge.Foot) continue;
            double ahead = x * edge.Out.X + z * edge.Out.Y, aside = Abs(z * edge.Out.X - x * edge.Out.Y);
            double since = Sqrt(2 * down / 9.81), speed = 9.81 * since + edge.Pace;
            double thick = .25 + .05 * down, off = (ahead - edge.Pace * since) / thick;
            double share = edge.Flow * Surge(clock - since) / (Sqrt(PI) * thick * speed) * Exp(-off * off) * (1 - Smooth(edge.Half - .6, edge.Half + .6, aside));
            if (share > 1e-5) return new(share, new((float)(edge.Out.X * edge.Pace), (float)(-9.81 * since), (float)(edge.Out.Y * edge.Pace)));
        }
        return default;
    }
}
