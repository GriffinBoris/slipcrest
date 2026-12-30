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
    private readonly ShaderMaterial _water = new(), _spray = new();
    private MultiMeshInstance3D _impacts = null!;
    private readonly PlaneMesh _grid = new() { Size = new Vector2(2, 2) };
    private bool? _optics;
    private ImageTexture _bed = null!, _inlet = null!, _reefs = null!;

    private static ImageTexture LoadField(string name, int size, Image.Format format)
    {
        var pixels = Godot.FileAccess.GetFileAsBytes($"res://assets/sand/{name}.bin");
        using var image = Image.CreateFromData(size, size, false, format, pixels);
        image.GenerateMipmaps();
        return ImageTexture.CreateFromImage(image);
    }

    internal void Setup(Sand terrain)
    {
        Name = "KestrelCoast";
        Mesh = _grid;
        MaterialOverride = _water;
        CastShadow = ShadowCastingSetting.Off;
        CustomAabb = new Aabb(-65536, -2, -65536, 131072, 4, 63576);
        Visible = false;
        _bed = terrain.region_height_texture();
        _inlet = terrain.region_layers_texture();
        _reefs = terrain.reef_texture();
        _impacts = BreakerSpray.Create(_spray);
        AddChild(_impacts);
        SetOptics(true);
    }

    internal void SetOptics(bool full)
    {
        if (_optics == full) return;
        _optics = full;
        _impacts.Visible = full;
        _grid.SubdivideWidth = _grid.SubdivideDepth = full ? 255 : 171;
        _water.Shader = GD.Load<Shader>(full ? "res://shaders/ocean.gdshader" : "res://shaders/ocean_light.gdshader");
        _water.SetShaderParameter("shelf", _bed);
        _water.SetShaderParameter("inlet", _inlet);
        _water.SetShaderParameter("reef_map", _reefs);
        _water.SetShaderParameter("spectrum", Spectrum);
        if (full)
            _water.SetShaderParameter("sunlight", Sunlight);
        _water.SetShaderParameter("wake_scale", Density / MapSide);
        if (_first != null) _water.SetShaderParameter("wake_a", _first.Texture);
        if (_second != null) _water.SetShaderParameter("wake_b", _second.Texture);
        _water.SetShaderParameter(Centers, _centers);
        _water.SetShaderParameter(Mask, _mask);
    }

    internal void Display(double time, bool visible)
    {
        if (Visible != visible) Visible = visible;
        if (!visible) return;
        float seconds = (float)(time % Surf.Period);
        _water.SetShaderParameter(TimeKey, seconds);
        if (_optics == true) _spray.SetShaderParameter(TimeKey, seconds);
    }

    internal void Capture(RideGame game)
    {
        if (_record && _history != null) WakeField.Capture(_history, game, game.sand.soil.SeaClock);
    }

    private void SetMask(int mask)
    {
        if (_mask == mask) return;
        _mask = mask;
        _water.SetShaderParameter(Mask, mask);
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
    private static Vector2 Snap(Vector2 p) => p.Snapped(8f);
    private WakeField Prepare(string name, string sampler)
    {
        var field = new WakeField(this, name, new(MapSide, MapSide), Density);
        _water.SetShaderParameter(sampler, field.Texture);
        return field;
    }

    internal void Sync(RideGame game, double time)
    {
        bool coast = false;
        int pages = 0;
        Vector2 a = default, b = default;
        for (int i = 0; i < game.active && i < game.cameras.Count; ++i)
        {
            var cam = game.cameras[i].As<Camera3D>();
            if (cam.Position.Z > -750 || cam.GlobalBasis.Z.Z < -.89f && cam.Position.Z > -1910) continue;
            coast = true;
            if (cam.Position.Z > Coast.Blend + 90 || cam.Position.Y > 135) continue;
            var p = new Vector2(cam.Position.X, cam.Position.Z);
            if (pages == 0) a = p;
            else b = p;
            ++pages;
        }
        Display(time + game.sand.sky_offset, coast);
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
            _water.SetShaderParameter(Centers, centers);
        }
        _first ??= Prepare("ShoreWake", "wake_a");
        if (pages == 2) _second ??= Prepare("ShoreWakeFar", "wake_b");
        int one = _first.Draw(_history, time, a);
        int two = pages == 2 ? _second!.Draw(_history, time, b) : 0;
        WakeCount = one + two;
        SetMask((one > 0 ? 1 : 0) | (two > 0 ? 2 : 0));
    }
}
