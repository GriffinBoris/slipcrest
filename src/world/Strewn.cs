using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;

namespace Slipcrest.World;

/// <summary>Loose natural pieces all over the island: broken lava, fallen sandstone,
/// beach rock, driftwood, weed and salt. Rules read the survey where a piece might
/// lie, so a new survey needs no new places. Every choice follows from the square
/// alone, and all replicas agree.</summary>
public partial class Strewn : Node3D
{
    /// <summary>What the survey knows of a place besides its height. Shares go from
    /// zero to one, Inland counts metres from the shore and Track is the wear of a way.</summary>
    internal readonly record struct Land(Color Tint, float Sand, float Lava, float Sandstone, float Salt, float Wet, float Inland, float Track);

    /// <summary>The same from the survey of the island.</summary>
    internal static Land Survey(double x, double z) => new(Island.Tint(x, z).SrgbToLinear(), (float)Island.Share(x, z, Soil.Sand), (float)Island.Share(x, z, Soil.Lava),
        (float)Island.Share(x, z, Soil.Sandstone), (float)Island.Share(x, z, Soil.Salt), (float)Island.Moisture(x, z), Island.Shore(x, z).X, (float)Island.Wear(x, z));

    /// <summary>A place under consideration. Slope is the rise per metre, Down points
    /// down it and Draw is a number between zero and one that belongs to the square.</summary>
    internal readonly record struct Spot(double X, double Z, double Height, double Slope, Vector2 Down, Land Land, double Draw);

    /// <summary>One piece per square of so many metres where Want exceeds a draw.
    /// Many small ones and few large lie between both sizes. Lean is the share of the
    /// slope it follows. Contour moves the piece to this height above the sea.</summary>
    internal sealed record Rule(string[] Shapes, double Cell, Func<Spot, Func<double, double, double>, double> Want, float Small, float Large,
        float Lean = 1, float Sink = 0, float Turn = Mathf.Pi, bool Downhill = false, double Contour = double.NaN);

    // Where the highest tide leaves its line. Keep it at the tide of strewn.gdshader.
    internal const double Tide = 1.1;
    private const float Tile = 64;

    internal static readonly Rule[] Rules =
    [
        new(["lava0", "lava1", "lava2"], 9, (at, _) => at.Land.Lava * Clump(at, 70, 1) * .75, .28f, 1.7f, .8f, .06f),
        new(["lava_heap"], 36, (at, _) => at.Land.Lava * Clump(at, 160, 2) * Below(at.Slope, .9), .7f, 1.5f, .7f, .1f),
        new(["lava_plate"], 20, (at, _) => at.Land.Lava * Clump(at, 90, 3) * Below(at.Slope, .45), .6f, 1.5f, 1, .05f),
        new(["shelf0", "shelf1", "shelf2"], 17, (at, _) => at.Land.Lava * Below(at.Slope, 1.1) * Above(at.Slope, .22) * (.18 + .5 * Clump(at, 120, 4)), .75f, 1.25f, 0, 0, .22f, true),
        new(["stone0", "stone1"], 5.5, (at, ground) => at.Land.Sandstone * Talus(at, ground) * .65, .22f, 1.5f, .9f, .08f),
        new(["slab0", "slab1", "slab_leaning"], 10, (at, ground) => at.Land.Sandstone * Talus(at, ground) * .8, .6f, 1.4f, .9f, .06f, .5f, true),
        new(["beachrock0", "beachrock1"], 3.4, (at, _) => at.Land.Sand * Below(at.Height, .75) * Above(at.Height, -.5) * Below(at.Slope, .16) * Above(Field(at.X, at.Z, 260, 5), .68) * .8, .8f, 1.7f, 1, .02f, .5f, true),
        new(["log0", "stump"], 30, (at, _) => Strand(at) * .42, .7f, 1.25f, 1, .06f, .5f, true),
        new(["tangle"], 13, (at, _) => Strand(at) * .40, .6f, 1.3f, 1, .02f, .6f, true),
        new(["wrack0", "wrack1"], 2.6, (at, _) => at.Land.Sand * Below(at.Slope, .3) * Above(Field(at.X, at.Z, 34, 6), .36), .8f, 1.15f, 1, .004f, .12f, true, Tide - .06),
        new(["crust0", "crust1"], 8, (at, _) => Above(at.Land.Salt, .6) * Below(at.Slope, .08) * Clump(at, 60, 7) * .6, .8f, 1.3f, 1)
    ];

    private static double Below(double value, double limit) => value < limit ? 1 : 0;
    private static double Above(double value, double limit) => value > limit ? 1 : 0;
    private static double Clump(in Spot at, double wave, int salt) => Clamp(2.2 * Field(at.X, at.Z, wave, salt) - .55, 0, 1);
    // The dry beach that only a storm reaches.
    private static double Strand(in Spot at) => at.Land.Sand * Above(at.Height, Tide + .15) * Below(at.Height, Tide + 1.7) * Below(at.Slope, .3) * Below(at.Land.Inland, 90);

    // What falls from a wall lies at its foot and leaves the middle of a canyon free.
    private static double Talus(in Spot at, Func<double, double, double> ground)
    {
        if (at.Slope > .75) return 0;
        double steep = 0;
        for (int i = 0; i < 8; i++)
        {
            var (z, x) = SinCos(i * PI / 4);
            steep = Max(steep, (ground(at.X + 11 * x, at.Z + 11 * z) - at.Height) / 11);
        }
        return Clamp((steep - .75) / .6, 0, 1);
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

    internal readonly record struct Piece(int Shape, Transform3D Pose, float Size, Color Ground);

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
        if (!double.IsNaN(rule.Contour))
        {
            // The line wanders a little up and down the beach.
            double aim = rule.Contour + .14 * (Field(x, z, 23, salt) - .5), move = slope < .004 ? 1e9 : (aim - height) / slope;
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
        // Some of the wood and the slabs lie the other way round.
        float yaw = rule.Turn * (float)(2 * Hash(i, j, salt + 4) - 1);
        if (rule.Downhill) yaw += Mathf.Atan2(down.X, down.Y) + (rule.Lean > 0 && Hash(i, j, salt + 5) < .5 ? Mathf.Pi : 0);
        var up = new Vector3((float)-gx * rule.Lean, 1, (float)-gz * rule.Lean).Normalized();
        var turn = new Basis(new Quaternion(Vector3.Up, up)) * new Basis(Vector3.Up, yaw);
        // A tile holds one of the shapes, so that all of its pieces are one draw.
        int shape = shapes[(int)(Hash((int)Floor(x / Tile), (int)Floor(z / Tile), salt + 6) * shapes.Length)];
        return new(shape, new(turn.Scaled(Vector3.One * size), new((float)x, (float)height - rule.Sink * size, (float)z)), size, under.Tint with { A = under.Wet });
    }

    private static readonly Lazy<(ShaderMaterial Hard, ShaderMaterial Soft, ShaderMaterial Weed)> Paints = new(() =>
    {
        var grain = GD.Load<Texture2D>("res://assets/sand/grain.jpg");
        ShaderMaterial Paint(string shader)
        {
            var paint = new ShaderMaterial { Shader = GD.Load<Shader>($"res://shaders/{shader}.gdshader") };
            paint.SetShaderParameter("grain", grain);
            return paint;
        }
        var hard = Paint("strewn");
        hard.SetShaderParameter("scans", GD.Load<CompressedTexture2DArray>("res://assets/landmarks/scans.webp"));
        hard.SetShaderParameter("form", GD.Load<CompressedTexture2DArray>("res://assets/landmarks/form.webp"));
        var weed = Paint("wrack");
        weed.SetShaderParameter("weed", GD.Load<Texture2D>("res://assets/landmarks/weed.webp"));
        return (hard, Paint("relic_drift"), weed);
    });

    /// <summary>Lay out everything within an area. What a machine can run into joins
    /// the solids, which the caller settles. Look then draws what is near.</summary>
    internal int Raise(Rect2 area, Func<double, double, double> ground, Func<double, double, Land> land, Func<double, double, float, bool> taken, LandmarkSolids solids)
    {
        var model = new LandmarkModel("nature");
        var shapes = model.Parts.Values.Where(part => part.Look == LandmarkModel.Look.Solid).ToArray();
        var pieces = Find([.. shapes.Select(part => part.Name)], area, ground, land, taken);
        var blocks = model.Solids.ToLookup(solid => solid.Part);
        foreach (var piece in pieces)
            foreach (var solid in blocks[shapes[piece.Shape].Name])
                // A wheel rolls over what is smaller.
                if (solid.Seat == LandmarkModel.Seat.Rigid && (solid.Radius + solid.Half.Y) * piece.Size > .16f) solids.Add(solid, piece.Pose);

        // A batch has the detail of its nearest piece, so what lies close together has
        // small ones. Small pieces end sooner than large ones.
        var cells = Array.ConvertAll(shapes, part => Rules.First(rule => rule.Shapes.Contains(part.Name)).Cell);
        foreach (var group in pieces.GroupBy(piece =>
        {
            float tile = cells[piece.Shape] < 5 ? Tile / 4 : cells[piece.Shape] < 18 ? Tile / 2 : Tile;
            return (piece.Shape, Small: piece.Size < .65f, Size: tile, X: (int)Floor(piece.Pose.Origin.X / tile), Z: (int)Floor(piece.Pose.Origin.Z / tile));
        }))
        {
            var part = shapes[group.Key.Shape];
            var lot = group.ToArray();
            var middle = new Vector3((group.Key.X + .5f) * group.Key.Size, lot[0].Pose.Origin.Y, (group.Key.Z + .5f) * group.Key.Size);
            var where = ((int)Floor(middle.X / Region), (int)Floor(middle.Z / Region));
            if (!_squares.TryGetValue(where, out var square)) _squares.Add(where, square = new());
            // What is flat casts no shadow worth drawing.
            square.Lots.Add(new(part, lot, middle, part.Range * (group.Key.Small ? .45f : 1) + group.Key.Size / 2,
                part.Name.StartsWith("wrack", StringComparison.Ordinal) ? Paints.Value.Weed : Paints.Value.Hard, part.Name[..4] is not ("wrac" or "crus" or "beac")));
            if (!group.Key.Small && model.Parts.TryGetValue(part.Name + "_foot", out var foot)) square.Lots.Add(new(foot, lot, middle, foot.Range + group.Key.Size / 2, Paints.Value.Soft, false));
        }
        return pieces.Count;
    }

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
        for (int i = 0; i < lot.Length; i++)
        {
            copies.SetInstanceTransform(i, lot[i].Pose with { Origin = lot[i].Pose.Origin - middle });
            if (hard) copies.SetInstanceCustomData(i, lot[i].Ground);
            else copies.SetInstanceColor(i, lot[i].Ground with { A = 1 });
        }
        home.AddChild(new MultiMeshInstance3D
        {
            Multimesh = copies, Position = middle, MaterialOverride = paint, VisibilityRangeEnd = range,
            // Broken rock hides a coarse outline, and small triangles cost more than their pixels.
            LodBias = .4f,
            CastShadow = shadow ? GeometryInstance3D.ShadowCastingSetting.On : GeometryInstance3D.ShadowCastingSetting.Off
        });
    }
}
