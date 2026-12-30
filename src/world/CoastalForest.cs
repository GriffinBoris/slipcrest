using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;

namespace Slipcrest.World;

/// <summary>The survey, collisions and both cameras share an immutable stand.
/// A cell is independent of visit order, visibility, world origin and peers.</summary>
internal sealed class CoastalForest
{
    internal const int Size = 32, Low = -2784, High = -1888;
    internal const int Variants = 6;
    private const int Capacity = 3072;
    private readonly Dictionary<Vector2I, Tree[]> _stands = [];
    private readonly Queue<Vector2I> _order = [];
    private readonly List<Tree> _buffer = new(25);
    private int _seed;
    private TerrainField? _ground;

    internal readonly record struct Tree(Vector3 Foot, float Height, float Width, float Angle, int Variant, float Shade, float Neighbours)
    {
        internal bool Pine => Variant < 3;
        internal float Radius => Width * (Pine ? .228f : .181f);
        internal float Length => Height * (Pine ? 16.4f : 10.8f);
        internal Vector2 Point => new(Foot.X, Foot.Z);
        internal Transform3D Frame { get; } = new(new Basis(Vector3.Up, Angle).ScaledLocal(new(Width, Height, Width)), Foot);
    }

    internal int Count => _stands.Count;

    internal void Reset(int seed, TerrainField? ground = null)
    {
        _seed = seed;
        _ground = ground;
        _stands.Clear();
        _order.Clear();
    }

    // Scramble only the coordinate and the field seed. Never consume the
    // simulation's random stream or depend on the order of dictionary entries.
    private static uint Key(int x, int z, int seed)
    {
        var a = unchecked((uint)x * 0x85ebca77 ^ (uint)z * 0xc2b2ae3d ^ (uint)seed * 0x27d4eb2f);
        a = unchecked((a ^ a >> 16) * 0x7feb352d);
        a = unchecked((a ^ a >> 15) * 0x846ca68b);
        return a ^ a >> 16;
    }

    internal static float Noise(float x, float z, int seed)
    {
        int i = Mathf.FloorToInt(x), j = Mathf.FloorToInt(z);
        float a = x - i, b = z - j;
        a *= a * (3 - 2 * a);
        b *= b * (3 - 2 * b);
        float Row(int row) => Mathf.Lerp(Key(i, row, seed), Key(i + 1, row, seed), a);
        return Mathf.Lerp(Row(j), Row(j + 1), b) * (1f / uint.MaxValue);
    }

    // This region is planar and camera independent. Low corridors split
    // mature stands and converge at the two natural water crossings.
    internal static float Habitat(float x, float z)
    {
        float stand = Noise(x * .016f, z * .021f, 215);
        float edge = Noise(x * .047f, z * .041f, 814);
        float lane = x - 216 + 15 * Mathf.Sin((z + 2350) * .027f) * Mathf.SmoothStep(40, 90, Mathf.Abs(z + 2320));
        float crossing = Mathf.SmoothStep(7, 18, Mathf.Abs(lane));
        float trail = Mathf.SmoothStep(4, 11, Mathf.Abs(x + 19 * Mathf.Sin(z * .036f)));
        // Groundwater and drifting sand keep the wind gap below Whaleback
        // open. Mature trees give way to young stands along its two banks.
        float swale = 1;
        if (Mathf.Abs(x + 828) < 43)
        {
            float bank = x + 828 - 4.6f * Mathf.Sin((z + 2390) * .035f)
                + 1.1f * Mathf.Cos((z + 2320) * .051f);
            swale = Mathf.SmoothStep(8.2f, 19 + 10 * edge, Mathf.Abs(bank));
        }
        return swale * crossing * trail * Mathf.SmoothStep(.28f, .63f, .68f * stand + .32f * edge);
    }

    internal Tree[] At(Vector2I cell)
    {
        if (cell.Y * Size < Low || cell.Y * Size >= High) return [];
        if (_stands.TryGetValue(cell, out var trees)) return trees;
        if (_stands.Count == Capacity) _stands.Remove(_order.Dequeue());
        trees = [.. Survey(cell)];
        _stands.Add(cell, trees);
        _order.Enqueue(cell);
        return trees;
    }

    /// <summary>The trees of a cell without a place in the cache, valid until the
    /// next call. The far forms read many thousands of cells once each.</summary>
    internal List<Tree> Survey(Vector2I cell)
    {
        _buffer.Clear();
        if (cell.Y * Size < Low || cell.Y * Size >= High) return _buffer;
        for (int j = 0; j < 5; ++j)
            for (int i = 0; i < 5; ++i)
            {
                int a = cell.X * 5 + i, b = cell.Y * 5 + j;
                uint state = Key(a, b, _seed ^ 0x58b8);
                float Next()
                {
                    state = unchecked(state * 1664525 + 1013904223);
                    return (state >> 8) * (1f / 16777216);
                }
                float x = (a + .12f + .76f * Next()) * (Size / 5f);
                float z = (b + .12f + .76f * Next()) * (Size / 5f);
                var zone = Coast.Sample(x, z);
                if (zone.Y < 41) continue;
                float y = (float)Coast.Height(x, z);
                if (zone.X < -.01f)
                {
                    // Salt spray and thin soil leave only scattered short
                    // pines on the stable inland terraces, never on sea stacks.
                    if (zone.Y < 59 || zone.X > -.71f || y < 10 ||
                        Next() >= .19f + .52f * Habitat(x, z)) continue;
                    if (Abs(Coast.Height(x + 1.4f, z) - y) > .86 ||
                        Abs(Coast.Height(x - 1.4f, z) - y) > .86 ||
                        Abs(Coast.Height(x, z + 1.4f) - y) > .86 ||
                        Abs(Coast.Height(x, z - 1.4f) - y) > .86) continue;
                    float shortPine = .31f + .35f * Next();
                    _buffer.Add(new(new Vector3(x, y - .27f, z), shortPine,
                        shortPine * (1.15f + .39f * Next()), Next() * Mathf.Tau,
                        (int)(3 * Next()), .64f + .39f * Next(), .1f));
                    continue;
                }
                if (y < .12f || y > 16) continue;
                float peat = Mathf.SmoothStep(.16f, .82f, zone.X);
                float shelter = (1 - Mathf.SmoothStep(7, 15, y)) * Mathf.SmoothStep(.12f, .72f, y);
                float coastal = Mathf.SmoothStep(58, 112, zone.Y) * (1 - Mathf.SmoothStep(141, 163, zone.Y));
                float density = Habitat(x, z) * shelter * (.82f * peat + .35f * coastal * (1 - peat));
                if (Next() >= density) continue;
                float pine = Mathf.Clamp(.11f + .79f * Mathf.SmoothStep(.72f, 2.15f, y) + .49f * (1 - peat), 0, 1);
                bool conifer = Next() < pine;
                int type = (int)(Next() * 3) + (conifer ? 0 : 3);
                float height = (.68f + .54f * Next() + .17f * Next()) * (.68f + .32f * Mathf.SmoothStep(67, 177, zone.Y));
                float radial = height * (.82f + .39f * Next());
                float angle = Next() * Mathf.Tau;
                float shade = .73f + .55f * Next();
                // Roots go down into the bed, never over a hollow in it.
                float seat = y + Min(0, _ground?.Sheet(x, z).X ?? 0) - .02f;
                _buffer.Add(new(new Vector3(x, seat, z), height, radial, angle, type, shade, density));
            }
        return _buffer;
    }

    internal bool Clear(Vector2 at, float radius)
    {
        if (at.Y < Low || at.Y >= High) return true;
        var low = (Vector2I)((at - Vector2.One * (radius + .5f)) / Size).Floor();
        var high = (Vector2I)((at + Vector2.One * (radius + .5f)) / Size).Floor();
        for (int j = low.Y; j <= high.Y; ++j)
            for (int i = low.X; i <= high.X; ++i)
                foreach (var tree in At(new(i, j)))
                {
                    float r = radius + tree.Radius;
                    if (at.DistanceSquaredTo(tree.Point) < r * r) return false;
                }
        return true;
    }

    // Project the vehicle capsule onto the vertical trunk, recomputing
    // the closest longitudinal point if a jump passes the tip. Flexible
    // branches, reeds and ferns cannot stop a vehicle.
    internal Vector4 Contact(Vector3 p, Vector3 axis, double radius, double reach, Vector4 best, out float lever)
    {
        lever = float.NaN;
        float r = (float)(radius + reach + .5);
        int x1 = Mathf.FloorToInt((p.X + r) / Size), z1 = Mathf.FloorToInt((p.Z + r) / Size);
        var horizontal = new Vector2(axis.X, axis.Z);
        float norm = Max(.00001f, horizontal.LengthSquared());
        for (int j = Mathf.FloorToInt((p.Z - r) / Size); j <= z1; ++j)
            for (int i = Mathf.FloorToInt((p.X - r) / Size); i <= x1; ++i)
                foreach (var tree in At(new(i, j)))
                {
                    var diff = p - tree.Foot;
                    if (diff.X * diff.X + diff.Z * diff.Z > r * r) continue;
                    float t = (float)Clamp(-(diff.X * axis.X + diff.Z * axis.Z) / norm, -reach, reach);
                    float h = diff.Y + t * axis.Y;
                    float tip = tree.Length * .73f;
                    if (h > tip || h < -.38f)
                    {
                        h = Clamp(h, -.38f, tip);
                        t = (float)Clamp(axis.Y * h - diff.Dot(axis), -reach, reach);
                    }
                    var offset = diff + axis * t - Vector3.Up * h;
                    double trunk = tree.Radius * (1 - .59 * Clamp(h / tip, 0, 1));
                    float overlap = (float)(radius + trunk) - offset.Length();
                    if (overlap <= best.W) continue;
                    var normal = offset.LengthSquared() > .00001f ? offset.Normalized() : -axis;
                    best = new(normal.X, normal.Y, normal.Z, overlap);
                    lever = t;
                }
        return best;
    }
}
