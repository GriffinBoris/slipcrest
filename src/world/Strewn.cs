using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.World;

/// <summary>Loose natural pieces all over the island: broken lava, fallen sandstone,
/// beach rock, driftwood, weed and salt. Rules read the survey where a piece might
/// lie, so a new survey needs no new places. Every choice follows from the square
/// alone, and all replicas agree.</summary>
public partial class Strewn : Node3D
{
    /// <summary>What the survey knows of a place besides its height. Shares go from
    /// zero to one, Inland counts metres from the shore, Track is the wear of a way, Level the
    /// height of a lake or a swamp and Swell the share of the ocean's waves that arrives.</summary>
    internal readonly record struct Land(Color Tint, float Sand, float Lava, float Sandstone, float Salt, float Wet, float Inland, float Track, float Gravel = 0, float Mud = 0, float Level = -64, float Swell = 0);

    /// <summary>The same from the survey of the island.</summary>
    internal static Land Survey(double x, double z) => new(Island.Tint(x, z).SrgbToLinear(), (float)Island.Share(x, z, Soil.Sand), (float)Island.Share(x, z, Soil.Lava),
        (float)Island.Share(x, z, Soil.Sandstone), (float)Island.Share(x, z, Soil.Salt), (float)Island.Moisture(x, z), (float)Island.Inland(x, z), (float)Island.Wear(x, z),
        (float)Island.Share(x, z, Soil.Gravel), (float)Island.Share(x, z, Soil.Mud), (float)Island.Standing(x, z), (float)Island.Swell(x, z));

    /// <summary>A place under consideration. Slope is the rise per metre, Down points
    /// down it and Draw is a number between zero and one that belongs to the square.</summary>
    internal readonly record struct Spot(double X, double Z, double Height, double Slope, Vector2 Down, Land Land, double Draw);

    /// <summary>One piece per square of so many metres where Want exceeds a draw.
    /// Many small ones and few large lie between both sizes. Lean is the share of the
    /// slope it follows. Contour moves the piece to this height above the sea, give or take
    /// half the spread. Weight is that of a cubic metre of what can be moved, and zero for
    /// what grew there. What is Whole does not fall apart into its blocks or branches, and
    /// what has Wood stands until something breaks it.</summary>
    internal sealed record Rule(string[] Shapes, double Cell, Func<Spot, Func<double, double, double>, double> Want, float Small, float Large,
        float Lean = 1, float Sink = 0, float Turn = Mathf.Pi, bool Downhill = false, double Contour = double.NaN, double Spread = 0, float Weight = 0, bool Whole = false, Timber.Wood? Wood = null);

    private const float Tile = 64;

    internal static readonly Rule[] Rules =
    [
        new(["lava0", "lava1", "lava2"], 9, (at, _) => (at.Land.Lava + .7 * Cinders(at)) * Clump(at, 70, 1) * .75, .28f, 1.7f, .8f, .06f, Weight: 2200),
        new(["lava_heap"], 36, (at, _) => at.Land.Lava * Clump(at, 160, 2) * Below(at.Slope, .9), .7f, 1.5f, .7f, .1f, Weight: 2200),
        new(["lava_plate"], 20, (at, _) => at.Land.Lava * Clump(at, 90, 3) * Below(at.Slope, .45), .6f, 1.5f, 1, .05f, Weight: 2200),
        new(["shelf0", "shelf1", "shelf2"], 17, (at, _) => at.Land.Lava * Above(at.Slope, .22) * (.18 + .5 * Clump(at, 120, 4)), .75f, 1.25f, 0, 0, .22f, true),
        new(["stone0", "stone1"], 5.5, (at, ground) => at.Land.Sandstone * Talus(at, ground) * .65, .22f, 1.5f, .9f, .08f, Weight: 2300),
        new(["slab0", "slab1", "slab_leaning"], 10, (at, ground) => at.Land.Sandstone * Talus(at, ground) * .8, .6f, 1.4f, .9f, .06f, .5f, true, Weight: 2300),
        new(["beachrock0", "beachrock1", "beachrock2"], 3.4, (at, _) => at.Land.Sand * Below(at.Slope, .16) * Surf(at) * Group(at, .66, 11) * Band(at, 2.5, 3.9) * .8, .8f, 1.7f, 1, .02f, .5f, true),
        new(["log0", "stump"], 30, (at, _) => Strand(at) * .42, .7f, 1.25f, 1, .06f, .5f, true, Weight: 650, Whole: true),
        new(["tangle"], 13, (at, _) => Strand(at) * .40, .6f, 1.3f, 1, .02f, .6f, true, Weight: 600),
        new(["wrack0", "wrack1"], 2.6, (at, _) => at.Land.Sand * Below(at.Slope, .3) * Clamp(3.2 * (Weeds(at) - .40), 0, 1), .62f, 1.55f, 1, .004f, .22f, true, Sea.High - .06),
        new(["crust0", "crust1"], 8, (at, _) => Above(at.Land.Salt, .6) * Above(at.Land.Tint.B, .4) * Below(at.Slope, .08) * Clump(at, 60, 7) * .6, .8f, 1.3f, 1),
        // Where the roll ends it goes on as a string, then as scraps, some of them from an older and higher tide.
        new(["wrack2"], 2.3, (at, _) => at.Land.Sand * Below(at.Slope, .3) * Clamp(4 * (Weeds(at) - .24), 0, 1) * Clamp(5 * (.62 - Weeds(at)), 0, 1) * .8, .6f, 1.4f, 1, .002f, .35f, true, Sea.High - .04, .08),
        new(["scrap0", "scrap1"], 2.1, (at, _) => at.Land.Sand * Below(at.Slope, .3) * Clamp(1.5 * (Weeds(at) - .12), 0, .75), .5f, 1.7f, 1, 0, Mathf.Pi, true, Sea.High, .32),
        new(["scrap0", "scrap1"], 3.1, (at, _) => at.Land.Sand * Below(at.Slope, .3) * Clamp(1.4 * (Weeds(at) - .42), 0, .5), .5f, 1.5f, 1, 0, Mathf.Pi, true, Sea.High + .42, .22),
        new(["cobble0", "cobble1", "cobble2"], 4.6, (at, ground) => (at.Land.Gravel - Cinders(at)) * (Clamp((Steep(at, ground) - at.Slope - .08) / .24, 0, 1) + .10 * Clump(at, 40, 9)), .35f, 2.4f, .9f, .05f, Weight: 2600),
        new(["snag0", "snag1", "snag2", "snag3"], 7, (at, _) => Swamp(at) * (.13 + .8 * Clump(at, 38, 10)), .7f, 1.45f, 0, .1f, Wood: Timber.Dead),
        new(["fallen0", "fallen1"], 13, (at, _) => Swamp(at) * .34, .8f, 1.3f, .6f, .05f, Weight: 800, Whole: true),
        // Blocks out in the surf, tall enough for waves to break on them.
        new(["stone0", "stone1", "slab_leaning"], 5.5, (at, _) => at.Land.Sand * Surf(at) * Group(at, .70, 13) * Band(at, -1.6, -.6) * Above(at.Land.Inland, -55) * .7, .8f, 2, 1, .12f, Weight: 2300)
    ];

    // Where real waves arrive. They wash the rock of an old beach out of the sand, in groups at
    // the foot of the dunes and never where one rides along the water. A quiet shore is all sand.
    private static double Surf(in Spot at) => Smooth(.6, .7, at.Land.Swell);

    // Groups some thirty metres wide that thin out at their edges, more of them on one stretch than on the next.
    private static double Group(in Spot at, double rare, int salt) =>
        Clamp(7 * (.55 * Field(at.X, at.Z, 27, salt) + .45 * Field(at.X, at.Z, 170, salt + 1) - rare), 0, 1);

    // Between two heights, give or take a little from place to place.
    private static double Band(in Spot at, double low, double high)
    {
        double lie = at.Height + .8 * (Field(at.X, at.Z, 19, 10) - .5);
        return Clamp(4 * (lie - low), 0, 1) * Clamp(4 * (high - lie), 0, 1);
    }

    // One tide lays its weed thickly on one stretch of beach and forgets the next.
    private static double Weeds(in Spot at) => .68 * Field(at.X, at.Z, 38, 6) + .32 * Field(at.X, at.Z, 9, 8);

    private static double Below(double value, double limit) => value < limit ? 1 : 0;
    private static double Above(double value, double limit) => value > limit ? 1 : 0;
    private static double Clump(in Spot at, double wave, int salt) => Clamp(2.2 * Field(at.X, at.Z, wave, salt) - .55, 0, 1);
    // Gravel as dark as the lava it came from.
    private static double Cinders(in Spot at) => at.Land.Gravel * Clamp((.075 - at.Land.Tint.G) / .03, 0, 1);
    // Mud under standing water or just above it, on the low coast.
    private static double Swamp(in Spot at) => Above(at.Land.Mud, .25) * Below(at.Height, 5) * Above(at.Land.Level - at.Height, -.25);
    // The dry beach that only a storm reaches.
    private static double Strand(in Spot at) => at.Land.Sand * Above(at.Height, Sea.High + .15) * Below(at.Height, Sea.High + 1.7) * Below(at.Slope, .3) * Below(at.Land.Inland, 90);

    // What falls from a wall lies at its foot and leaves the middle of a canyon free.
    private static double Talus(in Spot at, Func<double, double, double> ground) => at.Slope > .75 ? 0 : Clamp((Steep(at, ground) - .75) / .6, 0, 1);

    // The steepest rise around a place, over eleven metres.
    private static double Steep(in Spot at, Func<double, double, double> ground)
    {
        double steep = 0;
        for (int i = 0; i < 8; i++)
        {
            var (z, x) = SinCos(i * PI / 4);
            steep = Max(steep, (ground(at.X + 11 * x, at.Z + 11 * z) - at.Height) / 11);
        }
        return steep;
    }

    /// <summary>A number from zero to one for a square of the map.</summary>
    private static double Hash(int x, int z, int salt)
    {
        uint h = unchecked((uint)x * 0x9E3779B1u ^ (uint)z * 0x85EBCA77u ^ (uint)salt * 0xC2B2AE3Du);
        h = unchecked((h ^ h >> 15) * 0x2C1B3C6Du);
        h = unchecked((h ^ h >> 12) * 0x297A2D39u);
        return (h ^ h >> 15) / 4294967296.0;
    }

    // Smooth patches of so many metres.
    private static double Field(double x, double z, double wave, int salt)
    {
        x /= wave;
        z /= wave;
        int i = (int)Floor(x), j = (int)Floor(z);
        double f = x - i, g = z - j;
        (f, g) = (f * f * (3 - 2 * f), g * g * (3 - 2 * g));
        double At(int a, int b) => Hash(i + a, j + b, salt + 900);
        return (At(0, 0) * (1 - f) + At(1, 0) * f) * (1 - g) + (At(0, 1) * (1 - f) + At(1, 1) * f) * g;
    }

    /// <summary>Key has the rule and the square that laid it, above five bits for its parts.</summary>
    internal readonly record struct Piece(int Shape, Transform3D Pose, float Size, Color Ground, uint Key)
    {
        private const int Parts = 5, Wide = 11;
        internal static uint Name(int rule, int i, int j) =>
            (((uint)rule << Wide | (uint)(i + (1 << Wide - 1)) & (1 << Wide) - 1) << Wide | (uint)(j + (1 << Wide - 1)) & (1 << Wide) - 1) << Parts;
        internal static int Number(uint key) => (int)(key >> 2 * Wide + Parts);
        internal static Rule Rule(uint key) => Rules[Number(key)];
        internal static int Part(uint key) => (int)(key & (1 << Parts) - 1);
    }

    /// <summary>All pieces within an area, in the order of their squares.</summary>
    internal static List<Piece> Find(string[] shapes, Rect2 area, Func<double, double, double> ground, Func<double, double, Land> land, Func<double, double, float, bool> taken)
    {
        var found = new List<Piece>();
        for (int r = 0; r < Rules.Length; r++)
        {
            var rule = Rules[r];
            int salt = r * 16 + 1;
            int first = (int)Floor(area.Position.Y / rule.Cell), last = (int)Ceiling(area.End.Y / rule.Cell);
            int left = (int)Floor(area.Position.X / rule.Cell), right = (int)Ceiling(area.End.X / rule.Cell);
            var rows = new List<Piece>[last - first];
            var known = Array.ConvertAll(rule.Shapes, name => Array.IndexOf(shapes, name));
            Parallel.For(0, rows.Length, row =>
            {
                var pieces = rows[row] = [];
                for (int i = left; i < right; i++)
                    if (Lay(rule, known, i, first + row, salt, ground, land, taken) is { } piece) pieces.Add(piece);
            });
            foreach (var row in rows) found.AddRange(row);
        }
        return found;
    }

    private static Piece? Lay(Rule rule, int[] shapes, int i, int j, int salt, Func<double, double, double> ground, Func<double, double, Land> land, Func<double, double, float, bool> taken)
    {
        double x = (i + .1 + .8 * Hash(i, j, salt)) * rule.Cell, z = (j + .1 + .8 * Hash(i, j, salt + 1)) * rule.Cell;
        double height = ground(x, z);
        // The seabed and the high country hold nothing for most rules.
        if (height < -2.5) return null;
        const double d = 1.5;
        double gx = (ground(x + d, z) - ground(x - d, z)) / (2 * d), gz = (ground(x, z + d) - ground(x, z - d)) / (2 * d);
        double slope = Sqrt(gx * gx + gz * gz);
        // From a wall everything has fallen long ago.
        if (slope > 1.1) return null;
        if (!double.IsNaN(rule.Contour))
        {
            // The line wanders a little up and down the beach.
            double aim = rule.Contour + .14 * (Field(x, z, 23, 6) - .5) + rule.Spread * (Hash(i, j, salt + 7) - .5), move = slope < .004 ? 1e9 : (aim - height) / slope;
            if (Abs(move) > rule.Cell * .5) return null;
            (x, z, height) = (x + gx / slope * move, z + gz / slope * move, aim);
        }
        var under = land(x, z);
        double draw = Hash(i, j, salt + 2);
        var down = slope > 1e-4 ? new Vector2((float)(-gx / slope), (float)(-gz / slope)) : Vector2.Down;
        if (rule.Want(new(x, z, height, slope, down, under, draw), ground) * (1 - under.Track) <= draw) return null;
        double share = Hash(i, j, salt + 3);
        float size = Mathf.Lerp(rule.Small, rule.Large, (float)(share * share * share));
        if (taken(x, z, 1.5f * size)) return null;
        // Whoever made a track has rolled the stones aside.
        if (rule.Shapes[0][..4] is not ("wrac" or "scra" or "crus"))
        {
            double off = 1.5 + 1.2 * size;
            if (Max(Max(land(x - off, z).Track, land(x + off, z).Track), Max(land(x, z - off).Track, land(x, z + off).Track)) > .03) return null;
        }
        // Some of the wood and the slabs lie the other way round.
        float yaw = rule.Turn * (float)(2 * Hash(i, j, salt + 4) - 1);
        if (rule.Downhill) yaw += Mathf.Atan2(down.X, down.Y) + (rule.Lean > 0 && Hash(i, j, salt + 5) < .5 ? Mathf.Pi : 0);
        var up = new Vector3((float)-gx * rule.Lean, 1, (float)-gz * rule.Lean).Normalized();
        var turn = new Basis(new Quaternion(Vector3.Up, up)) * new Basis(Vector3.Up, yaw);
        // A tile holds one of the shapes, so that all of its pieces are one draw.
        int shape = shapes[(int)(Hash((int)Floor(x / Tile), (int)Floor(z / Tile), salt + 6) * shapes.Length)];
        return new(shape, new(turn.Scaled(Vector3.One * size), new((float)x, (float)height - rule.Sink * size, (float)z)), size, under.Tint with { A = 0 }, Piece.Name(salt >> 4, i, j));
    }

    /// <summary>The stones of a site where rock breaks up. Each is of what the ground there is
    /// made of, and named after a square that no rule reaches.</summary>
    internal static IEnumerable<Piece> Pile(string[] shapes, int site, Vector2 center, List<Transform3D> stones, Func<double, double, Land> land)
    {
        const int beyond = 950;
        var here = land(center.X, center.Y);
        string kind = here.Lava > Max(here.Sandstone, here.Gravel) ? "lava0" : here.Sandstone > here.Gravel ? "stone0" : "cobble0";
        int rule = Array.FindIndex(Rules, rule => rule.Shapes.Contains(kind));
        int shape = Array.IndexOf(shapes, Rules[rule].Shapes[site % Rules[rule].Shapes.Length]);
        for (int i = 0; i < stones.Count; i++)
        {
            var at = stones[i].Origin;
            yield return new(shape, stones[i], stones[i].Basis.Column0.Length(), land(at.X, at.Z).Tint with { A = 0 }, Piece.Name(rule, beyond + i, site));
        }
    }

    private static readonly Lazy<(ShaderMaterial Hard, ShaderMaterial Soft, ShaderMaterial Weed, ShaderMaterial Snag)> Paints = new(() =>
    {
        var grain = GD.Load<Texture2D>("res://assets/sand/grain.jpg");
        ShaderMaterial Paint(string shader)
        {
            var paint = new ShaderMaterial { Shader = GD.Load<Shader>($"res://shaders/{shader}.gdshader") };
            paint.SetShaderParameter("grain", grain);
            if (shader is "relic_drift") paint.SetShaderParameter("estuary_map", Runtime.GroundMaterial.COAST);
            return paint;
        }
        var hard = Paint("strewn");
        hard.SetShaderParameter("scans", GD.Load<CompressedTexture2DArray>("res://assets/landmarks/scans.webp"));
        hard.SetShaderParameter("form", GD.Load<CompressedTexture2DArray>("res://assets/landmarks/form.webp"));
        var weed = Paint("wrack");
        weed.SetShaderParameter("weed", GD.Load<Texture2D>("res://assets/landmarks/weed.webp"));
        // A dead trunk that broke is the same wood, and ends where it tore.
        var snag = (ShaderMaterial)hard.Duplicate();
        snag.Shader = GD.Load<Shader>("res://shaders/snag.gdshader");
        return (hard, Paint("relic_drift"), weed, snag);
    });

    /// <summary>The clock of the tide, which wets the ground and what lies on it.</summary>
    internal void Wet(float surf)
    {
        foreach (var paint in (ReadOnlySpan<ShaderMaterial>)[Paints.Value.Hard, Paints.Value.Soft, Paints.Value.Snag]) paint.SetShaderParameter("surf_seconds", surf);
    }

    /// <summary>Lay out everything within an area. What a machine can run into joins
    /// the solids, which the caller settles. Look then draws what is near.</summary>
    internal int Raise(Rect2 area, Func<double, double, double> ground, Func<double, double, Land> land, Func<double, double, float, bool> taken, LandmarkSolids solids)
    {
        var model = new LandmarkModel("nature");
        var pieces = Find(Shapes(model), area, ground, land, taken);
        var fragments = Part(model);
        Block(model, fragments, pieces, solids);
        Raise(model, fragments, pieces);
        return pieces.Count;
    }

    /// <summary>The fragments of every shape that can be moved, and none for the others.</summary>
    internal static Fragment[][] Part(LandmarkModel model) => [.. Hard(model).AsParallel().AsOrdered().Select(part =>
        Array.Find(Rules, rule => rule.Shapes.Contains(part.Name)) is { Weight: > 0 } rule ? Fragment.Split(model, part, rule.Whole) : [])];

    private static LandmarkModel.Part[] Hard(LandmarkModel model) => [.. model.Parts.Values.Where(part => part.Look == LandmarkModel.Look.Solid)];
    internal static string[] Shapes(LandmarkModel model) => Array.ConvertAll(Hard(model), part => part.Name);

    /// <summary>What a machine runs into, down to splinters as thick as a thumb.</summary>
    internal static void Block(LandmarkModel model, Fragment[][] fragments, List<Piece> pieces, LandmarkSolids solids)
    {
        const float thumb = .025f;
        var shapes = Shapes(model);
        var fixed_ = model.Solids.Where(solid => solid.Seat == LandmarkModel.Seat.Rigid).ToLookup(solid => solid.Part);
        for (int i = 0; i < pieces.Count; i++)
        {
            var piece = pieces[i];
            if (Piece.Rule(piece.Key).Wood is { } wood)
            {
                Timber.Plant(solids, piece.Key, i, Timber.Measure([.. fixed_[shapes[piece.Shape]]], piece.Pose), wood);
                continue;
            }
            float size = piece.Size, weight = Piece.Rule(piece.Key).Weight * size * size * size;
            if (weight == 0)
                foreach (var solid in fixed_[shapes[piece.Shape]]) solids.Add(solid, piece.Pose);
            for (int k = 0; k < fragments[piece.Shape].Length; k++)
            {
                var part = fragments[piece.Shape][k];
                if (part.Solids.All(solid => (solid.Half[(int)solid.Half.MinAxisIndex()] + solid.Radius) * size < thumb)) continue;
                solids.Add(piece.Key | (uint)k, i, new((piece.Pose.Basis * part.Turn).Orthonormalized(), piece.Pose * part.Middle), weight * part.Volume, weight * size * size * part.Build,
                    Array.ConvertAll(part.Solids, solid => LandmarkSolids.Lay(solid, piece.Pose)));
            }
        }
    }

    /// <summary>Sort the pieces into batches that Look hangs.</summary>
    internal void Raise(LandmarkModel model, Fragment[][] fragments, List<Piece> pieces)
    {
        var shapes = Hard(model);
        for (int i = 0; i < shapes.Length; i++)
            if (fragments[i].Length > 0) shapes[i] = Fragment.Mark(shapes[i], fragments[i]);
        (_shapes, _pieces) = (shapes, pieces);
        // Nothing else looks like a trunk that broke, so it is prepared before the first one does.
        for (int i = 0; i < shapes.Length; i++)
            if (Wooden(i)) Gather(i);
        // A batch has the detail of its nearest piece, so what lies close together has
        // small ones. Small pieces end sooner than large ones.
        var cells = Array.ConvertAll(shapes, part => Rules.First(rule => rule.Shapes.Contains(part.Name)).Cell);
        foreach (var group in pieces.GroupBy(piece =>
        {
            float tile = cells[piece.Shape] < 5 ? Tile / 4 : cells[piece.Shape] < 18 ? Tile / 2 : Tile;
            return (piece.Shape, Small: Small(piece.Size), Size: tile, X: (int)Floor(piece.Pose.Origin.X / tile), Z: (int)Floor(piece.Pose.Origin.Z / tile));
        }))
        {
            var part = shapes[group.Key.Shape];
            var lot = group.ToArray();
            var middle = new Vector3((group.Key.X + .5f) * group.Key.Size, lot[0].Pose.Origin.Y, (group.Key.Z + .5f) * group.Key.Size);
            var where = ((int)Floor(middle.X / Region), (int)Floor(middle.Z / Region));
            if (!_squares.TryGetValue(where, out var square)) _squares.Add(where, square = new());
            // What is flat casts no shadow worth drawing.
            square.Lots.Add(new(part, lot, middle, Range(part, lot[0].Size) + group.Key.Size / 2,
                part.Name[..4] is "wrac" or "scra" ? Paints.Value.Weed : Paints.Value.Hard, part.Name[..4] is not ("wrac" or "scra" or "crus" or "beac")));
            if (!group.Key.Small && model.Parts.TryGetValue(part.Name + "_foot", out var foot)) square.Lots.Add(new(foot, lot, middle, foot.Range + group.Key.Size / 2, Paints.Value.Soft, false));
        }
    }

    private static bool Small(float size) => size < .65f;
    private static float Range(LandmarkModel.Part part, float size) => part.Range * (Small(size) ? .45f : 1);

    /// <summary>Pieces of one shape that are drawn together.</summary>
    private readonly record struct Lot(LandmarkModel.Part Part, Piece[] Pieces, Vector3 Middle, float Range, Material Paint, bool Shadow);

    // A square of the map. Its batches exist only while somebody is near, since the
    // engine goes through all of them for each view and shadow, and the driver draws
    // nothing at all once the whole island has more than some ten thousand.
    private sealed class Square
    {
        internal readonly List<Lot> Lots = [];
        internal Node3D? Root;
        internal int Hung;
    }

    private const float Region = 256, Seen = 720, Gone = 900;
    private readonly Dictionary<(int X, int Z), Square> _squares = [];

    /// <summary>Hang what lies around the cameras and drop the rest. The budget is the
    /// number of new batches, a few per frame during a ride. Returns how many are missing.</summary>
    internal int Look(ReadOnlySpan<Vector3> eyes, int budget = int.MaxValue)
    {
        int missing = 0;
        foreach (var ((x, z), square) in _squares)
        {
            float far = float.MaxValue;
            foreach (var eye in eyes)
            {
                float dx = eye.X - Mathf.Clamp(eye.X, x * Region, (x + 1) * Region), dz = eye.Z - Mathf.Clamp(eye.Z, z * Region, (z + 1) * Region);
                far = Math.Min(far, dx * dx + dz * dz);
            }
            if (far > Gone * Gone && square.Root != null)
            {
                square.Root.QueueFree();
                (square.Root, square.Hung) = (null, 0);
            }
            if (far > Seen * Seen) continue;
            if (square.Root == null) AddChild(square.Root = new());
            for (; square.Hung < square.Lots.Count && budget > 0; budget--) Hang(square.Root, square.Lots[square.Hung++]);
            missing += square.Lots.Count - square.Hung;
        }
        return missing;
    }

    private readonly Dictionary<string, Mesh> _meshes = [];
    private Mesh Mesh(LandmarkModel.Part part) => _meshes.TryGetValue(part.Name, out var mesh) ? mesh : _meshes[part.Name] = LandmarkModel.Mesh(part);

    private void Hang(Node3D home, in Lot batch)
    {
        var (part, lot, middle, range, paint, shadow) = batch;
        bool hard = paint != Paints.Value.Soft;
        var copies = new MultiMesh
        {
            ResourceName = part.Name, TransformFormat = MultiMesh.TransformFormatEnum.Transform3D, Mesh = Mesh(part), UseCustomData = hard, UseColors = !hard, InstanceCount = lot.Length
        };
        for (int i = 0; i < lot.Length; i++) Put(copies, i, lot[i], middle);
        home.AddChild(new MultiMeshInstance3D
        {
            Multimesh = copies, Position = middle, MaterialOverride = paint, VisibilityRangeEnd = range,
            // Broken rock hides a coarse outline, and small triangles cost more than their pixels.
            LodBias = .4f,
            CastShadow = shadow ? GeometryInstance3D.ShadowCastingSetting.On : GeometryInstance3D.ShadowCastingSetting.Off
        });
    }
}
