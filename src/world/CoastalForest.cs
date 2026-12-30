using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.World;

/// <summary>The survey, collisions and both cameras share an immutable stand.
/// A cell is independent of visit order, visibility, world origin and peers.</summary>
internal sealed class CoastalForest
{
    internal const int Size = 32;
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

    /// <summary>How thickly trees stand here, from 0 to 1. Woods have clearings,
    /// and grassland a few trees of its own. Tracks stay open.</summary>
    internal static float Habitat(float x, float z)
    {
        double growth = Runtime.RideEvents.Runway(x, z) ? 0 : Island.Growth(x, z);
        if (growth < .04) return 0;
        double wood = Min(1, Island.Share(x, z, Soil.Litter) + .7 * Island.Share(x, z, Soil.Mud) + .16 * Island.Share(x, z, Soil.Turf));
        float stand = Noise(x * .016f, z * .021f, 215);
        float edge = Noise(x * .047f, z * .041f, 814);
        return (float)(growth * wood * (1 - Smooth(.02, .14, Island.Wear(x, z)))) * Mathf.SmoothStep(.22f, .57f, .68f * stand + .32f * edge);
    }

    // How far a place stands out over the ground some way around it, from 0 to 1.
    private static float Exposed(double x, double z, double y)
    {
        const double far = 26;
        double ring = Island.Height(x + far, z) + Island.Height(x - far, z) + Island.Height(x, z + far) + Island.Height(x, z - far);
        return (float)Smooth(1, 6, y - .25 * ring);
    }

    // Most of the island has no trees. Look at a cell from afar before searching it.
    private static bool Bare(Vector2I cell)
    {
        if (Max(Abs(cell.X + .5), Abs(cell.Y + .5)) * Size >= Island.Half) return true;
        for (int i = 0; i < 25; i++)
            if (Island.Growth((cell.X + i % 5 * .25) * Size, (cell.Y + i / 5 * .25) * Size) > .06) return false;
        return true;
    }

    internal Tree[] At(Vector2I cell)
    {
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
        if (Bare(cell)) return _buffer;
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
                float habitat = Habitat(x, z);
                if (Next() >= .86f * habitat || Groundwork.Taken(x, z, 2)) continue;
                float y = (float)Island.Height(x, z);
                double level = Island.Standing(x, z), damp = Island.Moisture(x, z);
                // Trees keep their feet out of lakes, streams and most of the tide.
                if (y < (Island.Share(x, z, Soil.Mud) > .3 ? .1 : 1.1) || y < level + .25) continue;
                double slope = Island.Slope(x, z);
                if (slope > .84 || Next() < Smooth(.45, .84, slope)) continue;
                // Wind takes most of the trees that stand out on a ridge. The rest
                // hold on in clumps and stay low.
                float bare = Exposed(x, z, y);
                if (Next() < bare * (Noise(x * .043f, z * .043f, 3391) < .58f ? 1 : .3f)) continue;
                // Alder in the wet, pine on the slopes, and short pine in thin soil.
                bool conifer = Next() < Mathf.Clamp(.95 - .9 * damp + .5 * Smooth(30, 120, y), .06, 1);
                int type = (int)(Next() * 3) + (conifer ? 0 : 3);
                float height = (1 - .42f * bare) * (.68f + .54f * Next() + .17f * Next()) * (.5f + .5f * Mathf.SmoothStep(.1f, .6f, habitat));
                float radial = height * (.82f + .39f * Next());
                float angle = Next() * Mathf.Tau;
                float shade = .73f + .55f * Next();
                // Roots go down into the bed, never over a hollow in it.
                float seat = y + Min(0, (float)(_ground?.Lift(x, z) ?? 0)) - .02f;
                _buffer.Add(new(new Vector3(x, seat, z), height, radial, angle, type, shade, habitat));
            }
        return _buffer;
    }

    internal bool Clear(Vector2 at, float radius)
    {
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
