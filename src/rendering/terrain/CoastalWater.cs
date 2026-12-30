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
    private static readonly StringName Centers = "wake_centers", Mask = "wake_mask";
    private const int MapSide = 512;
    private const float Density = 4;
    private static ImageTexture? _spectrum, _sunlight;
    // Wavelets and the light they gather. The wash uses the same.
    internal static ImageTexture Spectrum => _spectrum ??= LoadField("surf", 1024, Image.Format.Rgba8);
    internal static ImageTexture Sunlight => _sunlight ??= LoadField("sunlight", 512, Image.Format.Rg8);
    private WakeHistory? _history;
    private WakeField? _first, _second;
    private bool _record;
    private double _displayed = double.NegativeInfinity;
    private Vector4 _centers;
    private int _mask, _pages;
    public int WakeCount { get; private set; }
    // The sea is one grid around the camera. Lakes and streams lie still in the
    // world and have a square of their own for every cell of the survey.
    private readonly ShaderMaterial _water = new(), _lakes = new();
    private MeshInstance3D? _pools;
    private readonly PlaneMesh _grid = new() { Size = new Vector2(2, 2) };
    private bool? _optics;

    private static ImageTexture LoadField(string name, int size, Image.Format format)
    {
        var pixels = Godot.FileAccess.GetFileAsBytes($"res://assets/sand/{name}.bin");
        using var image = Image.CreateFromData(size, size, false, format, pixels);
        image.GenerateMipmaps();
        return ImageTexture.CreateFromImage(image);
    }

    internal void Setup()
    {
        Name = "Water";
        Mesh = _grid;
        MaterialOverride = _water;
        CastShadow = ShadowCastingSetting.Off;
        CustomAabb = new Aabb(-65536, -4, -65536, 131072, 8, 131072);
        Visible = false;
        AddChild(_pools = new MeshInstance3D { Name = "Lakes", Mesh = Pools(), MaterialOverride = _lakes, CastShadow = ShadowCastingSetting.Off });
        SetOptics(true);
    }

    internal void SetOptics(bool full)
    {
        if (_optics == full) return;
        _optics = full;
        _grid.SubdivideWidth = _grid.SubdivideDepth = full ? 255 : 171;
        _water.Shader = GD.Load<Shader>(full ? "res://shaders/ocean.gdshader" : "res://shaders/ocean_light.gdshader");
        _lakes.Shader = GD.Load<Shader>(full ? "res://shaders/lake.gdshader" : "res://shaders/lake_light.gdshader");
        Bind("spectrum", Spectrum);
        if (full)
            Bind("sunlight", Sunlight);
        Bind("wake_scale", Density / MapSide);
        if (_first != null) Bind("wake_a", _first.Texture);
        if (_second != null) Bind("wake_b", _second.Texture);
        Bind(Centers, _centers);
        Bind(Mask, _mask);
    }

    private void Bind(StringName key, Variant value)
    {
        _water.SetShaderParameter(key, value);
        _lakes.SetShaderParameter(key, value);
    }

    private static ArrayMesh? Pools()
    {
        var points = new List<Vector3>();
        var corners = new Dictionary<int, int>();
        var order = new List<int>();
        int side = Island.Coarse;
        int Corner(int at)
        {
            if (corners.TryGetValue(at, out int known)) return known;
            points.Add(new(at % side * 4 - Island.Half, (float)Island.Pool(at), at / side * 4 - Island.Half));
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
        if (order.Count == 0) return null;
        var normals = new Vector3[points.Count];
        Array.Fill(normals, Vector3.Up);
        var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points.ToArray();
        arrays[(int)Mesh.ArrayType.Normal] = normals;
        arrays[(int)Mesh.ArrayType.Index] = order.ToArray();
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return mesh;
    }

    internal void Display(double time, bool visible)
    {
        if (Visible != visible) Visible = visible;
        if (!visible) return;
        Bind(TimeKey, (float)(time % Sea.Period));
    }

    internal void Capture(RideGame game)
    {
        if (_record && _history != null) WakeField.Capture(_history, game);
    }

    private void SetMask(int mask)
    {
        if (_mask == mask) return;
        _mask = mask;
        Bind(Mask, mask);
    }

    internal void Reset()
    {
        _record = false;
        _history?.Clear();
        WakeCount = _pages = 0;
        _displayed = double.NegativeInfinity;
        SetMask(0);
    }

    // Both eyes use one grid when they are close. Distant riders can
    // each see their own section, even if one is following another peer.
    // Move in whole texels to preserve the phase across camera changes.
    // A lake or stream close enough to show a wake.
    private static bool Shallows(Vector2 p)
    {
        for (int i = 0; i < 9; i++)
        {
            var q = p + (i == 8 ? Vector2.Zero : Vector2.FromAngle(i * Mathf.Pi / 4) * 40);
            if (Island.Standing(q.X, q.Y) > -60) return true;
        }
        return false;
    }

    private static Vector2 Snap(Vector2 p) => p.Snapped(8f);
    private WakeField Prepare(string name, string sampler)
    {
        var field = new WakeField(this, name, new(MapSide, MapSide), Density);
        Bind(sampler, field.Texture);
        return field;
    }

    internal void Sync(RideGame game, double time)
    {
        int pages = 0;
        Vector2 a = default, b = default;
        for (int i = 0; i < game.active && i < game.cameras.Count; ++i)
        {
            var cam = game.cameras[i].As<Camera3D>();
            var p = new Vector2(cam.Position.X, cam.Position.Z);
            if (Island.Shore(p.X, p.Y).X > 90 && !Shallows(p) || cam.Position.Y > Island.Height(p.X, p.Y) + 90) continue;
            if (pages == 0) a = p;
            else b = p;
            ++pages;
        }
        Display(time + game.sand.sky_offset, true);
        _record = pages > 0;
        if (!_record)
        {
            WakeCount = _pages = 0;
            SetMask(0);
            return;
        }
        _history ??= new WakeHistory();
        if (pages == 2 && a.DistanceSquaredTo(b) < 48 * 48)
        {
            a = (a + b) * .5f;
            pages = 1;
        }
        a = Snap(a);
        b = pages == 2 ? Snap(b) : default;
        var centers = new Vector4(a.X, a.Y, b.X, b.Y);
        if (_displayed == time && _pages == pages && centers == _centers) return;
        _pages = pages;
        _displayed = time;
        if (_centers != centers)
        {
            _centers = centers;
            Bind(Centers, centers);
        }
        _first ??= Prepare("ShoreWake", "wake_a");
        if (pages == 2) _second ??= Prepare("ShoreWakeFar", "wake_b");
        int one = _first.Draw(_history, time, a);
        int two = pages == 2 ? _second!.Draw(_history, time, b) : 0;
        WakeCount = one + two;
        SetMask((one > 0 ? 1 : 0) | (two > 0 ? 2 : 0));
    }
}
