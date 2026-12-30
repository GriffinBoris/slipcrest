using Godot;
using static System.MathF;

namespace Slipcrest.World;

/// <summary>Skylight that reaches the inside of a plant through its own leaves.
/// The leaf area is gathered in a coarse grid, and rays towards the sky lose
/// light to every cell they cross. The plant stores the result in its colours,
/// so the crown stays dark between its boughs at any distance.</summary>
internal sealed class CrownShade
{
    private const int Side = 28;
    private static readonly (Vector3 Ray, float Weight)[] Sky = Dome();
    private readonly float[] _leaf = new float[Side * Side * Side];
    private readonly Vector3 _low, _cell;

    internal CrownShade(Vector3 low, Vector3 high)
    {
        _low = low;
        _cell = (high - low).Max(Vector3.One * .05f) / (Side - .01f);
    }

    private static (Vector3, float)[] Dome()
    {
        var rays = new (Vector3, float)[13];
        rays[0] = (Vector3.Up, 1);
        for (int i = 0; i < 12; i++)
        {
            var (y, x) = SinCos(i < 6 ? .95f : .38f);
            rays[i + 1] = (new Vector3(x, 0, 0).Rotated(Vector3.Up, i * Tau / 6 + i / 6 * .5f) + Vector3.Up * y, i < 6 ? .85f : .5f);
        }
        return rays;
    }

    internal void Add(Vector3 at, float area)
    {
        var i = (Vector3I)((at - _low) / _cell).Floor();
        if (Inside(i)) _leaf[Index(i)] += area * .5f / (_cell.X * _cell.Y * _cell.Z);
    }

    private static bool Inside(Vector3I i) => (uint)i.X < Side && (uint)i.Y < Side && (uint)i.Z < Side;
    private static int Index(Vector3I i) => (i.Y * Side + i.Z) * Side + i.X;

    /// <summary>The share of the open sky, from 0 to 1.</summary>
    internal float At(Vector3 at)
    {
        float light = 0, total = 0, step = _cell[(int)_cell.MinAxisIndex()];
        foreach (var (ray, weight) in Sky)
        {
            float depth = 0;
            for (float t = step * .8f; ; t += step)
            {
                var i = (Vector3I)((at + ray * t - _low) / _cell).Floor();
                if (!Inside(i)) break;
                depth += _leaf[Index(i)];
            }
            light += weight * Exp(-depth * step);
            total += weight;
        }
        return light / total;
    }
}
