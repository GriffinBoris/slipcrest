using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;

namespace Slipcrest.Gameplay;

/// <summary>The map, solo trial and network race use the same sixteen swept gates.</summary>
public partial class BasinCircuit : RefCounted
{
    internal const int Gates = 16, Total = 2 * Gates;
    internal const float Width = 13;
    internal static Vector2 Center => TerrainField.Center;
    internal static Vector2 Start => Points[0];
    internal static readonly Vector2 TagCenter = new(-111, 41);
    internal const double TagRadius = 87;
    private static readonly Vector2[] Points = Enumerable.Range(0, Gates).Select(Point).ToArray();
    private static readonly Vector2[] Axes = Enumerable.Range(0, Gates)
        .Select(i => Gate(i - 1).DirectionTo(Gate(i + 1))).ToArray();

    public Vector2 previous { get; set; }
    public int passed { get; private set; }
    public double elapsed { get; private set; }
    public bool done { get; private set; }
    public Godot.Collections.Array<double> splits { get; } = new() { 0, 0 };
    public double best { get; set; }

    private static Vector2 Point(int i)
    {
        var center = Center;
        if (i < 4) return center + new Vector2(42, -53 + i * 40);
        if (i < 8) return center + new Vector2(0, 80) + Vector2.FromAngle((float)((i - 3.5) * PI / 4)) * 42;
        if (i < 12) return center + new Vector2(-42, 53 - (i - 8) * 40);
        return center - new Vector2(0, 80) + Vector2.FromAngle((float)((i - 11.5) * PI / 4 + PI)) * 42;
    }

    public static Vector2 Gate(int n) => Points[Mathf.PosMod(n, Gates)];
    public static Vector2 Tangent(int n) => Axes[Mathf.PosMod(n, Gates)];
    public static Vector2 Grid(int seat) => Points[0] + new Vector2((float)((seat % 5 - 2) * 4.6), -5 - seat / 5 * 10);

    public void Reset(Vector2 at)
    {
        previous = at;
        passed = 0;
        elapsed = splits[0] = splits[1] = 0;
        done = false;
    }

    public bool Advance(Vector2 at, double dt, bool valid)
    {
        if (done) return false;
        elapsed += dt;
        Vector2 target = Gate(passed + 1), axis = Tangent(passed + 1);
        Vector2 prior = previous, delta = at - prior;
        previous = at;
        double gap = (target - prior).Dot(axis), reach = delta.Dot(axis);
        if (!valid || gap <= 0 || reach < gap || delta.LengthSquared() > 100) return false;
        var crossing = prior + delta * (float)(gap / reach);
        if (crossing.DistanceSquaredTo(target) > Width * Width) return false;
        passed++;
        if (passed == Gates) splits[0] = elapsed - dt * (1 - gap / reach);
        if (passed == Total)
        {
            elapsed -= dt * (1 - gap / reach);
            splits[1] = elapsed - splits[0];
            done = true;
            if (best == 0 || elapsed < best) best = elapsed;
        }
        return true;
    }

    public string Cue() => done
        ? FormattableString.Invariant($"Finish   /   {elapsed:F2} s   •   Best {best:F2} s")
        : FormattableString.Invariant($"Lap {1 + passed / Gates} / 2   •   Gate {1 + passed % Gates:00} / {Gates}   •   {elapsed:F1} s");
}
