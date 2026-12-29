using Godot;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

/// <summary>One shared world-space surface. Each view reads its own opaque
/// depth buffer for the current shoreline, including freshly cut tracks.</summary>
public partial class WashSurface : MeshInstance3D
{
    private static readonly StringName Seconds = "seconds", Active = "disturbed";
    private readonly ShaderMaterial _material = new();
    private WakeHistory? _history;
    private SubViewport? _field;
    private MultiMesh? _batch;
    private float[]? _buffer;
    private double _displayed = double.NegativeInfinity;
    private bool _nearby;
    private Shader? _clear, _light;
    public bool Optics { get; private set; } = true;
    public int WakeCount { get; private set; }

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
        _material.Shader = Optics ? _clear : _light;
        MaterialOverride = _material;
        VisibilityRangeEnd = 1400;
    }

    public void SetOptics(bool enabled)
    {
        if (Optics == enabled) return;
        Optics = enabled;
        _material.Shader = enabled ? _clear : _light;
        if (_field == null) return;
        _material.SetShaderParameter("field_scale", WakeHistory.Scale);
        _material.SetShaderParameter("ripple_map", _field.GetTexture());
        _material.SetShaderParameter(Active, WakeCount != 0);
        if (double.IsFinite(_displayed)) _material.SetShaderParameter(Seconds, _displayed);
    }

    // Allocate only at the wash. Use a single additive draw for all wheels,
    // independent of the number of chase cameras or replay views.
    private void Prepare()
    {
        _history = new();
        _buffer = new float[WakeHistory.Batch * WakeHistory.Stride];
        _field = new SubViewport
        {
            Name = "WakeField",
            Disable3D = true,
            TransparentBg = true,
            UseHdr2D = true,
            Size = new(WakeHistory.Width, WakeHistory.Height),
            RenderTargetUpdateMode = SubViewport.UpdateMode.Disabled
        };
        AddChild(_field);
        _batch = new MultiMesh
        {
            TransformFormat = MultiMesh.TransformFormatEnum.Transform2D,
            UseCustomData = true,
            Mesh = new QuadMesh { Size = Vector2.One },
            InstanceCount = WakeHistory.Batch,
            VisibleInstanceCount = 0,
            CustomAabb = new Aabb(-Vector3.One, new(WakeHistory.Width + 2, WakeHistory.Height + 2, 2))
        };
        _field.AddChild(new MultiMeshInstance2D
        {
            Multimesh = _batch,
            Material = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/wake_field.gdshader") }
        });
        _material.SetShaderParameter("field_scale", WakeHistory.Scale);
        _material.SetShaderParameter("ripple_map", _field.GetTexture());
    }

    public void Reset()
    {
        _history?.Clear();
        _nearby = false;
        _displayed = double.NegativeInfinity;
        if (WakeCount != 0) _material.SetShaderParameter(Active, false);
        WakeCount = 0;
    }

    // Sample after physics, before presentation interpolation. The fixed
    // cadence also covers low render rates and both split layouts.
    internal void Capture(RideGame game)
    {
        if (!_nearby || _history == null || !_history.Due(game.sand.clock)) return;
        for (int i = 0; i < game.active; ++i)
            _history.Sample(game.riders[i].As<Machine>().physics);
        if (!game.session.playing) return;
        if (game.session is RoomRide room)
        {
            long now = (long)Time.GetTicksMsec();
            foreach (var pair in room.peers)
            {
                var peer = pair.Value.As<RoomRider>();
                if (now - peer.seen <= 220) _history.Sample(peer.model.physics);
            }
        }
        else if (game.session.remote is { } other) _history.Sample(other.physics);
    }

    public void Sync(RideGame game, bool watching)
    {
        if (!Visible) return;
        _nearby = watching && game.session is RoomRide room &&
            Position.DistanceSquaredTo(room.focus(game).p) < 400 * 400;
        for (int i = 0; i < game.active && !_nearby; ++i)
            _nearby = Position.DistanceSquaredTo(game.riders[i].As<Machine>().p) < 400 * 400;
        if (!_nearby && WakeCount == 0) return;
        if (_history == null) Prepare();
        Display(game.sand.clock);
    }

    public void Display(double time)
    {
        if (_history == null || time == _displayed) return;
        _displayed = time;
        _material.SetShaderParameter(Seconds, time);
        int count = _history.Write(time, _buffer!);
        if ((WakeCount > 0) != (count > 0)) _material.SetShaderParameter(Active, count != 0);
        if (WakeCount != count) _batch!.VisibleInstanceCount = count;
        WakeCount = count;
        if (count == 0) return;
        _batch!.Buffer = _buffer!;
        _field!.RenderTargetUpdateMode = SubViewport.UpdateMode.Once;
    }
}
