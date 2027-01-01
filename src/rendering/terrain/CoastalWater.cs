using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Rendering.Terrain;

namespace Slipcrest.Runtime;

/// <summary>A single world surface. The vertex shader centers the sampling
/// grid around the camera rendering this view, including a remote spectator.
/// The surface and wave phases themselves never follow a camera.</summary>
public partial class CoastalWater : MeshInstance3D
{
    private static readonly StringName TimeKey = "seconds";
    private static ImageTexture? _spectrum, _sunlight;
    // Wavelets and the light they gather. The wash uses the same.
    internal static ImageTexture Spectrum => _spectrum ??= LoadField("surf", 1024, Image.Format.Rgba8);
    internal static ImageTexture Sunlight => _sunlight ??= LoadField("sunlight", 512, Image.Format.Rg8);
    // The sea is one grid around the camera. Lakes and streams lie still in the
    // world and have a square of their own for every cell of the survey. A crest that
    // curls has a mesh of its own as well, drawn over the sea.
    private readonly ShaderMaterial _water = new(), _lakes = new(), _lips = new() { RenderPriority = 1 }, _spray = new() { RenderPriority = 2 };
    private WakeField _wakes = null!;
    private bool? _optics;
    private readonly SeaSight[] _sights = [new(), new()];

    private static ImageTexture LoadField(string name, int size, Image.Format format)
    {
        var pixels = Godot.FileAccess.GetFileAsBytes($"res://assets/sand/{name}.bin");
        using var image = Image.CreateFromData(size, size, false, format, pixels);
        image.GenerateMipmaps();
        return ImageTexture.CreateFromImage(image);
    }

    internal void Setup(WakeField wakes)
    {
        _wakes = wakes;
        Name = "Water";
        MaterialOverride = _water;
        CastShadow = ShadowCastingSetting.Off;
        CustomAabb = new Aabb(-65536, -5, -65536, 131072, 15, 131072);
        Visible = false;
        AddChild(new MeshInstance3D { Name = "Lakes", Mesh = Pools(), MaterialOverride = _lakes, CastShadow = ShadowCastingSetting.Off });
        _spray.Shader = GD.Load<Shader>("res://shaders/crash.gdshader");
        Breakers.Stand(this, _lips, _spray);
        SetOptics(true);
    }

    internal void SetOptics(bool full)
    {
        if (_optics == full) return;
        _optics = full;
        Mesh = Grid(full ? 144 : 104);
        _water.Shader = GD.Load<Shader>(full ? "res://shaders/ocean.gdshader" : "res://shaders/ocean_light.gdshader");
        _lakes.Shader = GD.Load<Shader>(full ? "res://shaders/lake.gdshader" : "res://shaders/lake_light.gdshader");
        _lips.Shader = GD.Load<Shader>(full ? "res://shaders/breaker.gdshader" : "res://shaders/breaker_light.gdshader");
        Bind("spectrum", Spectrum);
        if (full)
            Bind("sunlight", Sunlight);
        _wakes.Bind(_water);
        _wakes.Bind(_lakes);
    }

    private void Bind(StringName key, Variant value)
    {
        _water.SetShaderParameter(key, value);
        _lakes.SetShaderParameter(key, value);
        _lips.SetShaderParameter(key, value);
    }

    /// <summary>A square from -1 to 1, so many cells to each side of the middle. They
    /// run outward ring by ring, so near waves hide the far ones before those cost
    /// anything. WATER_HALF_GRID in the shaders is the same number.</summary>
    private static ArrayMesh Grid(int half)
    {
        int side = 2 * half + 1, count = 0;
        var points = new Vector3[side * side];
        for (int i = 0; i < points.Length; i++) points[i] = new((float)(i % side - half) / half, 0, (float)(i / side - half) / half);
        var order = new int[24 * half * half];
        void Cell(int x, int z)
        {
            int a = (z + half) * side + x + half;
            foreach (int corner in (ReadOnlySpan<int>)[a, a + 1, a + side, a + 1, a + side + 1, a + side]) order[count++] = corner;
        }
        for (int ring = 0; ring < half; ring++)
        {
            for (int i = -ring - 1; i <= ring; i++) { Cell(i, -ring - 1); Cell(i, ring); }
            for (int i = -ring; i < ring; i++) { Cell(-ring - 1, i); Cell(ring, i); }
        }
        var normals = new Vector3[points.Length];
        Array.Fill(normals, Vector3.Up);
        return Sheet(points, normals, order);
    }

    private static ArrayMesh Sheet(Vector3[] points, Vector3[] normals, int[] order)
    {
        var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points;
        arrays[(int)Mesh.ArrayType.Normal] = normals;
        arrays[(int)Mesh.ArrayType.Index] = order;
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return mesh;
    }

    private static ArrayMesh? Pools()
    {
        var points = new List<Vector3>();
        var normals = new List<Vector3>();
        var corners = new Dictionary<int, int>();
        var order = new List<int>();
        int side = Island.Coarse;
        int Corner(int at)
        {
            if (corners.TryGetValue(at, out int known)) return known;
            double level = Island.Pool(at);
            points.Add(new(at % side * 4 - Island.Half, (float)level, at / side * 4 - Island.Half));
            // A stream comes down a hill. Where it ends it is level.
            double Beside(int other) => other >= 0 && other < side * side && Island.Pool(other) > -60 ? Island.Pool(other) : level;
            normals.Add(new Vector3((float)(Beside(at - 1) - Beside(at + 1)), 8, (float)(Beside(at - side) - Beside(at + side))).Normalized());
            return corners[at] = points.Count - 1;
        }
        for (int at = 0; at < side * (side - 1); at++)
        {
            if (Island.Pool(at) < -60 || at % side == side - 1 || Island.Pool(at + 1) < -60 || Island.Pool(at + side) < -60 || Island.Pool(at + side + 1) < -60) continue;
            // The banks hide where the sheet runs on under them, but not beside a tunnel.
            if (World.Groundwork.Open(at % side * 4 - Island.Half + 2, at / side * 4 - Island.Half + 2, 3)) continue;
            int a = Corner(at), b = Corner(at + 1), c = Corner(at + side), d = Corner(at + side + 1);
            order.AddRange([a, b, c, b, d, c]);
        }
        return order.Count == 0 ? null : Sheet(points.ToArray(), normals.ToArray(), order.ToArray());
    }

    /// <summary>Shows the water of this moment. The sea itself is left out while none of
    /// these cameras can see any of it. Lakes and breakers stay.</summary>
    internal void Display(double time, params ReadOnlySpan<Camera3D?> cameras)
    {
        bool open = cameras.Length == 0;
        for (int i = 0; i < cameras.Length && !open; i++) open = cameras[i] is { } camera && _sights[i].Open(camera);
        Layers = open ? 1u : 0;
        Visible = true;
        Bind(TimeKey, (float)(time % Swell.Period));
        _spray.SetShaderParameter(TimeKey, (float)(time % Swell.Period));
    }
}
