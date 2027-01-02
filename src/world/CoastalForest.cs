using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.World;

/// <summary>Every tree of the woods. The survey of the island says where they stand, so they
/// are laid out once, and all cameras, riders and trunks share them.</summary>
internal sealed class CoastalForest
{
    internal const int Size = 32;
    internal const int Variants = 6;
    /// <summary>How far up its form an alder parts into its limbs.</summary>
    internal static float Fork(int variant) => variant < 3 ? float.MaxValue : 1.48f + (variant - 3) * .77f;
    // How far the tip of a pine leans.
    private static readonly float[] Leans = [1.1027f, .53881f, .89491f];
    /// <summary>Where the middle of the trunk is so far up a form. None of them is straight.</summary>
    internal static Vector3 Heart(int variant, float height)
    {
        float t = height / 16.4f;
        return Vector3.Up * height + (variant < 3
            ? PlantSkin.Direction(.89f * variant) * (Leans[variant] * t * t) + new Vector3(MathF.Sin(7 * t), 0, MathF.Sin(5 * t)) * (.29f * t)
            : PlantSkin.Direction(.57f * variant) * (.176f * Mathf.Clamp(height / Fork(variant), 0, 1.6f)));
    }
    // A cell has so many squares on a side, and at most one tree in each.
    private const int Side = 5;
    private readonly Tree[] _trees;
    private readonly Dictionary<Vector2I, (int First, int Count)> _stands = [];

    /// <summary>A pine or an alder, and the square that it has for itself.</summary>
    internal readonly record struct Tree(Vector3 Foot, float Height, float Width, float Angle, int Variant, float Shade, float Neighbours, Vector2I Square)
    {
        internal bool Pine => Variant < 3;
        internal Vector2 Point => new(Foot.X, Foot.Z);
        internal uint Key => Timber.Name(Square);
        /// <summary>The trunk as it is drawn.</summary>
        internal Timber.Trunk Trunk => Pine ? new(Foot, Vector3.Up, 16.4f * Height, .228f * Width, .0128f * Width / Height) : new(Foot, Vector3.Up, 10.8f * Height, .181f * Width, .013f * Width / Height);
        internal Transform3D Frame { get; } = new(new Basis(Vector3.Up, Angle).ScaledLocal(new(Width, Height, Width)), Foot);
    }

    internal CoastalForest(Func<double, double, double> lift)
    {
        const int half = (int)(Island.Half / Size);
        var rows = new List<Tree>[2 * half];
        Parallel.For(0, rows.Length, row =>
        {
            var trees = rows[row] = [];
            for (int i = -half; i < half; i++) Survey(new(i, row - half), lift, trees);
        });
        _trees = [.. rows.SelectMany(row => row)];
        for (int i = 0, first = 0; i < _trees.Length; i = first)
        {
            var cell = Cell(_trees[i]);
            while (first < _trees.Length && Cell(_trees[first]) == cell) first++;
            _stands.Add(cell, (i, first - i));
        }
    }

    private static Vector2I Cell(in Tree tree) => (Vector2I)((Vector2)tree.Square / Side).Floor();

    internal ReadOnlySpan<Tree> Trees => _trees;
    /// <summary>The trees of a cell.</summary>
    internal ReadOnlySpan<Tree> At(Vector2I cell) => _stands.TryGetValue(cell, out var stand) ? _trees.AsSpan(stand.First, stand.Count) : [];

    // Scramble only the square and a salt, so that no tree depends on another.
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

    private static void Survey(Vector2I cell, Func<double, double, double> lift, List<Tree> trees)
    {
        if (Bare(cell)) return;
        for (int j = 0; j < Side; ++j)
            for (int i = 0; i < Side; ++i)
            {
                int a = cell.X * Side + i, b = cell.Y * Side + j;
                uint state = Key(a, b, 0x58b8);
                float Next()
                {
                    state = unchecked(state * 1664525 + 1013904223);
                    return (state >> 8) * (1f / 16777216);
                }
                float x = (a + .12f + .76f * Next()) * (Size / (float)Side);
                float z = (b + .12f + .76f * Next()) * (Size / (float)Side);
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
                float seat = y + Min(0, (float)lift(x, z)) - .02f;
                trees.Add(new(new Vector3(x, seat, z), height, radial, angle, type, shade, habitat, new(a, b)));
            }
    }

    /// <summary>Whether no tree grows within so many metres, broken or not.</summary>
    internal bool Clear(Vector2 at, float radius)
    {
        var low = (Vector2I)((at - Vector2.One * (radius + .5f)) / Size).Floor();
        var high = (Vector2I)((at + Vector2.One * (radius + .5f)) / Size).Floor();
        for (int j = low.Y; j <= high.Y; ++j)
            for (int i = low.X; i <= high.X; ++i)
                foreach (ref readonly var tree in At(new(i, j)))
                {
                    float r = radius + tree.Trunk.Radius;
                    if (at.DistanceSquaredTo(tree.Point) < r * r) return false;
                }
        return true;
    }
}
