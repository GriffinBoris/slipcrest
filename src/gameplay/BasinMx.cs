#nullable disable
using Godot;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class BasinMx : RefCounted
{
    // Two full laps. Positive Z down the east straight, then counterclockwise
    // in XZ. Gate zero is also the finish. Check the swept line at physics rate.
    public static readonly Vector2 CENTER = new Vector2(149.0f, -123.0f);
    public static readonly Vector2 START = CENTER + new Vector2(42.0f, -53.0f);
    public const int COUNT = 16;
    public const int LAPS = 2;
    public const int TOTAL = COUNT * LAPS;
    public const double WIDTH = 13.0;
    public static readonly Vector2 TAG_CENTER = new Vector2(-111.0f, 41.0f);
    public const double TAG_RADIUS = 87.0;

    public static Vector2 gate(int index)
    {
        return BasinCircuit.Gate(index);
    }

    public static Vector2 tangent(int index)
    {
        return BasinCircuit.Tangent(index);
    }

    public static Vector2 grid(int seat)
    {
        return BasinCircuit.Grid(seat);
    }

    public static double prepared(Vector2 p)
    {
        return TerrainField.Prepared(p);
    }

    public static double surface(Vector2 p, double h)
    {
        return TerrainField.Basin(p, h);
    }
}
