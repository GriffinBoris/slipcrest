using Godot;
using Slipcrest.World;

namespace Slipcrest.Runtime;

/// <summary>A landmark on its piece of the island under the game's own sky, for
/// looking at and timing one at a time. The survey comes from the folder in
/// ISLAND_SURVEY. Without it the ground is flat.</summary>
public partial class LandmarkStage : Node3D
{
    private const int Side = 4096;
    private readonly DesertSky _sky = new();
    private byte[] _height = [], _tint = [], _cover = [], _state = [], _shore = [];
    private Transform3D _anchor;
    public Landmarks Landmarks { get; private set; } = null!;
    private Landmarks.Site _site;
    private Strewn? _strewn;

    internal double Ground(double x, double z)
    {
        if (_height.Length == 0) return 0;
        double u = Math.Clamp((x + 4096) / 2, 0, Side - 2), v = Math.Clamp((z + 4096) / 2, 0, Side - 2);
        int i = (int)u, j = (int)v;
        double At(int a, int b) => BitConverter.ToUInt16(_height, 2 * (a + b * Side)) / 128.0 - 64;
        double f = u - i, g = v - j;
        return (At(i, j) * (1 - f) + At(i + 1, j) * f) * (1 - g) + (At(i, j + 1) * (1 - f) + At(i + 1, j + 1) * f) * g;
    }

    private Color Tint(double x, double z)
    {
        if (_tint.Length == 0) return new Color(.8f, .66f, .47f);
        int i = Math.Clamp((int)Math.Round((x + 4096) / 4), 0, 2047), j = Math.Clamp((int)Math.Round((z + 4096) / 4), 0, 2047), n = 4 * (i + j * 2048);
        return new Color(_tint[n] / 255f, _tint[n + 1] / 255f, _tint[n + 2] / 255f).SrgbToLinear();
    }

    internal Strewn.Land Land(double x, double z)
    {
        int at = Math.Clamp((int)Math.Round((x + 4096) / 4), 0, 2047) + 2048 * Math.Clamp((int)Math.Round((z + 4096) / 4), 0, 2047);
        return new(Tint(x, z), _cover[8 * at] / 255f, _cover[8 * at + 4] / 255f, _cover[8 * at + 5] / 255f, _cover[8 * at + 6] / 255f,
            _state[4 * at] / 255f, (_shore[2 * at] - 128) * 4, _tint[4 * at + 3] / 255f);
    }

    /// <summary>Everything that lies about within so many metres of the stage.</summary>
    public int strew(double half)
    {
        var watch = System.Diagnostics.Stopwatch.StartNew();
        Landmarks.Solids.Settle();
        var strewn = Landmarks.Strew(new((float)(_site.At.X - half), (float)(_site.At.Y - half), (float)(2 * half), (float)(2 * half)), Ground, Land);
        GD.Print($"strewn in {watch.ElapsedMilliseconds} ms, {Landmarks.Solids.Blocks.Count} solids");
        _strewn = strewn;
        return Landmarks.Solids.Blocks.Count;
    }

    /// <summary>The largest of the pieces of one shape that lie near the stage.</summary>
    public Vector3 piece(string name, double half)
    {
        string[] shapes = [.. new LandmarkModel("nature").Parts.Values.Where(part => part.Look == LandmarkModel.Look.Solid).Select(part => part.Name)];
        var found = Strewn.Find(shapes, new((float)(_site.At.X - half), (float)(_site.At.Y - half), (float)(2 * half), (float)(2 * half)), Ground, Land, (_, _, _) => false);
        return found.Where(piece => shapes[piece.Shape] == name).OrderByDescending(piece => piece.Size).Select(piece => piece.Pose.Origin).FirstOrDefault(point(0, 0, 0, false));
    }

    /// <summary>How many pieces of each shape the whole island holds, and one of them.</summary>
    public void tally()
    {
        string[] shapes = [.. new LandmarkModel("nature").Parts.Values.Where(part => part.Look == LandmarkModel.Look.Solid).Select(part => part.Name)];
        var watch = System.Diagnostics.Stopwatch.StartNew();
        var found = Strewn.Find(shapes, new(-4096, -4096, 8192, 8192), Ground, Land, (_, _, _) => false);
        GD.Print($"{found.Count} pieces on the island in {watch.ElapsedMilliseconds} ms");
        foreach (var kind in found.GroupBy(piece => shapes[piece.Shape]).OrderBy(kind => kind.Key))
            GD.Print($"  {kind.Key}: {kind.Count()}, largest at {kind.MaxBy(piece => piece.Size).Pose.Origin}");
    }

    /// <summary>A name is a landmark, or a place without one as x,z.</summary>
    public int raise(string name, int climate, double sea)
    {
        var folder = System.Environment.GetEnvironmentVariable("ISLAND_SURVEY");
        if (!string.IsNullOrEmpty(folder))
        {
            _height = File.ReadAllBytes(Path.Combine(folder, "height.bin"));
            _tint = File.ReadAllBytes(Path.Combine(folder, "tint.bin"));
            _cover = File.ReadAllBytes(Path.Combine(folder, "cover.bin"));
            _state = File.ReadAllBytes(Path.Combine(folder, "state.bin"));
            _shore = File.ReadAllBytes(Path.Combine(folder, "shore.bin"));
        }
        AddChild(_sky);
        _sky.quality(true);
        _sky.conditions(climate, 0, []);
        // The shadows of the old desert's mountains do not belong here.
        RenderingServer.GlobalShaderParameterSet("ridge_sun", Vector2.Zero);
        var bare = name.Split(',');
        _site = bare.Length == 2 ? new("", new(float.Parse(bare[0]), float.Parse(bare[1])), 0) : Landmarks.Sites.First(site => site.Model == name);
        _anchor = new(new Basis(Vector3.Up, _site.Yaw), new(_site.At.X, (float)Ground(_site.At.X, _site.At.Y), _site.At.Y));
        AddChild(Landmarks = new());
        var watch = System.Diagnostics.Stopwatch.StartNew();
        if (bare.Length == 1) Landmarks.Raise(_site, new LandmarkModel(name), Ground, Tint);
        Landmarks.Animate(1.4, climate == 2 ? 1 : climate == 1 ? .3f : 0);
        GD.Print($"{name} raised in {watch.ElapsedMilliseconds} ms");
        Bed(1, 0, 150);
        Bed(4, 150, 620);
        Bed(16, 620, 3200);
        AddChild(new MeshInstance3D
        {
            Mesh = new PlaneMesh { Size = new(9000, 9000) },
            Position = new(_site.At.X, (float)sea, _site.At.Y),
            MaterialOverride = new StandardMaterial3D { AlbedoColor = new Color(.03f, .13f, .16f, .82f), Transparency = BaseMaterial3D.TransparencyEnum.Alpha, Roughness = .12f }
        });
        return Landmarks.FindChildren("*", "MeshInstance3D", true, false).Count;
    }

    /// <summary>The effects and shadows of the balanced preset, for timing.</summary>
    public void balanced(bool on)
    {
        _sky.quality(true, !on, false);
        RenderingServer.DirectionalSoftShadowFilterSetQuality(on ? RenderingServer.ShadowQuality.SoftLow : RenderingServer.ShadowQuality.SoftHigh);
        RenderingServer.DirectionalShadowAtlasSetSize(on ? 2048 : 4096, true);
    }

    private void Bed(int step, int from, int to)
    {
        int n = 2 * to / step + 1;
        var points = new Vector3[n * n];
        var normals = new Vector3[n * n];
        var shade = new Color[n * n];
        double x0 = Math.Round(_site.At.X / 16) * 16 - to, z0 = Math.Round(_site.At.Y / 16) * 16 - to;
        for (int j = 0; j < n; j++)
            for (int i = 0; i < n; i++)
            {
                double x = x0 + i * step, z = z0 + j * step;
                int at = i + j * n;
                points[at] = new((float)x, (float)Ground(x, z) - (step > 1 ? .02f * step : 0), (float)z);
                normals[at] = new Vector3((float)(Ground(x - 2, z) - Ground(x + 2, z)), 4, (float)(Ground(x, z - 2) - Ground(x, z + 2))).Normalized();
                shade[at] = Tint(x, z);
            }
        var corners = new List<int>();
        int hole = from / step, mid = (n - 1) / 2;
        for (int j = 0; j < n - 1; j++)
            for (int i = 0; i < n - 1; i++)
            {
                if (from > 0 && i >= mid - hole + 1 && i < mid + hole - 1 && j >= mid - hole + 1 && j < mid + hole - 1) continue;
                int a = i + j * n;
                corners.AddRange([a, a + 1, a + n, a + 1, a + n + 1, a + n]);
            }
        var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points;
        arrays[(int)Mesh.ArrayType.Normal] = normals;
        arrays[(int)Mesh.ArrayType.Color] = shade;
        arrays[(int)Mesh.ArrayType.Index] = corners.ToArray();
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        var paint = new ShaderMaterial { Shader = GD.Load<Shader>("res://tests/landmark_ground.gdshader") };
        paint.SetShaderParameter("grain", GD.Load<Texture2D>("res://assets/sand/grain.jpg"));
        var holes = Landmarks.Passages.SelectMany(passage => passage.Holes).ToArray();
        paint.SetShaderParameter("count", holes.Length);
        paint.SetShaderParameter("holes", holes.Select(hole => new Vector4((float)hole.X, (float)hole.Z, (float)hole.TurnX, (float)hole.TurnZ)).ToArray());
        paint.SetShaderParameter("shapes", holes.Select(hole => new Vector4((float)hole.Long, (float)hole.Wide, (float)hole.Round, 0)).ToArray());
        AddChild(new MeshInstance3D { Mesh = mesh, MaterialOverride = paint });
    }

    /// <summary>A point beside the landmark, this far above its ground or above the
    /// floor of its tunnel.</summary>
    public Vector3 point(double x, double z, double rise, bool under)
    {
        var p = _anchor * new Vector3((float)x, 0, (float)z);
        if (under && Landmarks.Passages.Count > 0) return p with { Y = (float)(Landmarks.Passages[0].Foot(p.X, p.Z) + rise) };
        return p with { Y = Math.Max((float)Ground(p.X, p.Z), -.3f) + (float)rise };
    }

    /// <summary>What the game does for all of its cameras, all at once.</summary>
    public void look(Vector3 from)
    {
        if (_strewn == null) return;
        var watch = System.Diagnostics.Stopwatch.StartNew();
        _strewn.Look([from]);
        GD.Print($"{_strewn.FindChildren("*", "MultiMeshInstance3D", true, false).Count} batches near, in {watch.ElapsedMilliseconds} ms");
    }

    public float rise(double x, double z) => (float)Ground(x, z);

    /// <summary>A machine to judge the size by.</summary>
    public void machine(double x, double z, double yaw, string name, bool under)
    {
        var body = new MeshInstance3D { Mesh = VehicleRig.catalog(VehicleRig.HEAVY)[name].AsGodotArray()[0].As<Mesh>() };
        AddChild(body);
        body.Transform = _anchor * new Transform3D(new Basis(Vector3.Up, (float)yaw), Vector3.Zero);
        body.Position = point(x, z, .35, under);
    }
}
