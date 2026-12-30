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
    private WakeField _wakes = null!;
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

    internal void Setup(Sand terrain, WakeField wakes)
    {
        _wakes = wakes;
        Name = "KestrelCoast";
        Mesh = _grid;
        MaterialOverride = _water;
        CastShadow = ShadowCastingSetting.Off;
        CustomAabb = new Aabb(-65536, -4, -65536, 131072, 10, 63576);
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
        _wakes.Bind(_water);
    }

    internal void Display(double time, bool visible)
    {
        if (Visible != visible) Visible = visible;
        if (!visible) return;
        float seconds = (float)(time % Swell.Period);
        _water.SetShaderParameter(TimeKey, seconds);
        if (_optics == true) _spray.SetShaderParameter(TimeKey, seconds);
    }

    internal void Sync(RideGame game, double time)
    {
        bool coast = false;
        for (int i = 0; i < game.active && i < game.cameras.Count; ++i)
        {
            var cam = game.cameras[i].As<Camera3D>();
            coast |= cam.Position.Z <= -750 && (cam.GlobalBasis.Z.Z >= -.89f || cam.Position.Z <= -1910);
        }
        Display(time + game.sand.sky_offset, coast);
    }
}
