using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

/// <summary>A single world surface. The vertex shader centers the sampling
/// grid around the camera rendering this view, including a remote spectator.
/// The surface and wave phases themselves never follow a camera.</summary>
public partial class CoastalWater : MeshInstance3D
{
    private static readonly StringName TimeKey = "seconds";
    private static ImageTexture? _spectrum;
    private readonly ShaderMaterial _water = new();
    private readonly PlaneMesh _grid = new() { Size = new Vector2(2, 2) };
    private bool? _optics;
    private ImageTexture _bed = null!, _inlet = null!;

    internal void Setup(Sand terrain)
    {
        Name = "KestrelCoast";
        Mesh = _grid;
        MaterialOverride = _water;
        CastShadow = ShadowCastingSetting.Off;
        CustomAabb = new Aabb(-65536, -2, -65536, 131072, 4, 63576);
        Visible = false;
        if (_spectrum == null)
        {
            var pixels = Godot.FileAccess.GetFileAsBytes("res://assets/sand/surf.bin");
            using var image = Image.CreateFromData(1024, 1024, false, Image.Format.Rgba8, pixels);
            image.GenerateMipmaps();
            _spectrum = ImageTexture.CreateFromImage(image);
        }
        _bed = terrain.park_texture();
        _inlet = terrain.light_texture();
        SetOptics(true);
    }

    internal void SetOptics(bool full)
    {
        if (_optics == full) return;
        _optics = full;
        _grid.SubdivideWidth = _grid.SubdivideDepth = full ? 255 : 171;
        _water.Shader = GD.Load<Shader>(full ? "res://shaders/ocean.gdshader" : "res://shaders/ocean_light.gdshader");
        _water.SetShaderParameter("shelf", _bed);
        _water.SetShaderParameter("inlet", _inlet);
        _water.SetShaderParameter("spectrum", _spectrum!);
    }

    internal void Display(double time, bool visible)
    {
        if (Visible != visible) Visible = visible;
        if (visible) _water.SetShaderParameter(TimeKey, (float)(time % Surf.Period));
    }

    internal void Sync(RideGame game, double time)
    {
        bool coast = false;
        for (int i = 0; i < game.active && i < game.cameras.Count; ++i)
        {
            var cam = game.cameras[i].As<Camera3D>();
            if (cam.Position.Z > -750 || cam.GlobalBasis.Z.Z < -.89f && cam.Position.Z > -1910) continue;
            coast = true;
            break;
        }
        Display(time, coast);
    }
}
