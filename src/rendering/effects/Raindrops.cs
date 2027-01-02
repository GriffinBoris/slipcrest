using Godot;
using Slipcrest.Runtime;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Rendering.Effects;

/// <summary>The drops that fall past one camera, and their splashes on hard ground and water. As
/// with the grains of a storm, all of it happens in raindrops.gdshader.</summary>
internal sealed partial class Raindrops : MultiMeshInstance3D
{
    // As in the shader: drops in three rooms around the eye, and splashes.
    private const int Count = 4096 + 8192 + 7168 + 4096, Turns = 128;
    // All rooms repeat within so many metres.
    private const float Round = 144;
    private static readonly StringName Rain = "rain", Pace = "pace", Drift = "drift";
    private static ArrayMesh? _quads;
    private readonly ShaderMaterial _material = WheelSpray.Material("raindrops", 118);
    private Vector2 _drift;
    private double _clock = double.NaN;

    // Godot needs a constructor without arguments.
    public Raindrops() : this(1) { }

    /// <summary>Their priority puts them before the rain in the distance, which is drawn over the finished scene.</summary>
    internal Raindrops(uint layer)
    {
        Layers = layer;
        CastShadow = ShadowCastingSetting.Off;
        CustomAabb = new(Vector3.One * -50000, Vector3.One * 100000);
        MaterialOverride = _material;
        Visible = false;
        Multimesh = new MultiMesh { TransformFormat = MultiMesh.TransformFormatEnum.Transform3D, Mesh = _quads ??= StormGrains.Quads(Turns), InstanceCount = Count / Turns };
        for (int i = 0; i < Multimesh.InstanceCount; i++) Multimesh.SetInstanceTransform(i, Transform3D.Identity);
    }

    internal void Climate(int index) => _material.SetShaderParameter("climate", index);

    /// <summary>At is the machine that the camera follows, and pace how fast that goes.</summary>
    internal void Follow(SandSimulation soil, Vector3 at, Vector3 pace)
    {
        double rate = soil.Rainfall(at.X, at.Z, at.Y), step = DesertSky.Clock - _clock;
        _clock = DesertSky.Clock;
        Visible = rate > .2;
        if (!Visible) return;
        var air = soil.AirAt(at);
        var wind = new Vector2(air.X, air.Z) * .8f;
        if (Math.Abs(step) < .25) _drift = (_drift + wind * (float)step).PosMod(Round);
        _material.SetShaderParameter(Rain, rate);
        _material.SetShaderParameter(Pace, pace);
        _material.SetShaderParameter(Drift, new Vector4(_drift.X, _drift.Y, wind.X, wind.Y));
    }
}
