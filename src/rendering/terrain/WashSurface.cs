using Godot;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

/// <summary>One shared world-space surface. Each view reads its own opaque
/// depth buffer for the current shoreline, including freshly cut tracks.</summary>
public partial class WashSurface : MeshInstance3D
{
    private static readonly StringName Seconds = "seconds";
    private readonly ShaderMaterial _material = new();
    private readonly WakeField _wakes;
    private double _displayed = double.NegativeInfinity;
    private Shader? _clear, _light;
    public bool Optics { get; private set; } = true;

    internal WashSurface(WakeField wakes) => _wakes = wakes;

    public override void _Ready()
    {
        Name = "WashSurface";
        Position = new(Wash.X, Wash.Level, Wash.Z);
        // Concentrate samples around each observer in the vertex shader.
        Mesh = new PlaneMesh
        {
            Size = new(2 * Wash.Radius, (float)(2 * Wash.Radius / Wash.Aspect)),
            SubdivideWidth = 191, SubdivideDepth = 143
        };
        ExtraCullMargin = .25f;
        CastShadow = ShadowCastingSetting.Off;
        _clear = GD.Load<Shader>("res://shaders/wash.gdshader");
        _light = GD.Load<Shader>("res://shaders/wash_light.gdshader");
        Bind();
        MaterialOverride = _material;
        VisibilityRangeEnd = 1400;
    }

    private void Bind()
    {
        _material.Shader = Optics ? _clear : _light;
        _material.SetShaderParameter("spectrum", CoastalWater.Spectrum);
        if (Optics) _material.SetShaderParameter("sunlight", CoastalWater.Sunlight);
        if (double.IsFinite(_displayed)) _material.SetShaderParameter(Seconds, _displayed);
        _wakes.Bind(_material);
    }

    public void SetOptics(bool enabled)
    {
        if (Optics == enabled) return;
        Optics = enabled;
        Bind();
    }

    public void Display(double time)
    {
        if (!Visible || time == _displayed) return;
        _displayed = time;
        _material.SetShaderParameter(Seconds, time);
    }
}
