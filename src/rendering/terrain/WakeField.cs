using Godot;
using Slipcrest.Runtime;

namespace Slipcrest.Rendering.Terrain;

/// <summary>Wakes and spray of every machine that rides in water. Each water
/// surface reads the same maps, one around each camera, and both cameras see the
/// same sheets. The maps cost the same at any resolution or frame rate.</summary>
internal partial class WakeField : Node3D
{
    private const int Side = 768;
    private const float Density = 6;
    private static readonly StringName Centers = "wake_centers", Mask = "wake_mask";

    // One square map of heights, foam and silt, drawn in one pass.
    private sealed class Page
    {
        private readonly SubViewport _view;
        private readonly MultiMesh _batch;
        private readonly float[] _buffer = new float[WakeHistory.Batch * WakeHistory.Stride];
        internal Texture2D Texture { get; }
        internal int Count { get; private set; }

        internal Page(Node owner, string name)
        {
            _view = new SubViewport
            {
                Name = name, Disable3D = true, TransparentBg = true, UseHdr2D = true, Size = new(Side, Side),
                RenderTargetUpdateMode = SubViewport.UpdateMode.Disabled
            };
            owner.AddChild(_view);
            _batch = new MultiMesh
            {
                TransformFormat = MultiMesh.TransformFormatEnum.Transform2D, UseColors = true, UseCustomData = true,
                Mesh = new QuadMesh { Size = Vector2.One }, InstanceCount = WakeHistory.Batch, VisibleInstanceCount = 0,
                CustomAabb = new Aabb(-Vector3.One, new(Side + 2, Side + 2, 2))
            };
            var material = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/wake_field.gdshader") };
            material.SetShaderParameter("pitch", Density);
            _view.AddChild(new MultiMeshInstance2D { Multimesh = _batch, Material = material });
            Texture = _view.GetTexture();
            // An empty stroke compiles the pass before the first contact.
            Fill(1);
        }

        private void Fill(int count)
        {
            Count = count;
            _batch.VisibleInstanceCount = count;
            _batch.Buffer = _buffer;
            _view.RenderTargetUpdateMode = SubViewport.UpdateMode.Once;
        }

        internal bool Draw(WakeHistory history, double time, Vector2 center)
        {
            int count = history.Write(time, _buffer, center, Side, Density);
            if (count == 0) return false;
            Fill(count);
            return true;
        }
    }

    private readonly WakeHistory _history = new();
    private readonly List<ShaderMaterial> _surfaces = [];
    private readonly MultiMesh _sheets = new()
    {
        TransformFormat = MultiMesh.TransformFormatEnum.Transform3D, UseColors = true, UseCustomData = true
    };
    private readonly float[] _flight = new float[WakeHistory.Sheets * WakeHistory.SheetStride];
    private Page _first = null!, _second = null!;
    private double _displayed = double.NegativeInfinity;
    private Vector4 _centers;
    private int _mask;

    /// <summary>Strokes drawn on both maps, and sheets in the air.</summary>
    public int WakeCount => ((_mask & 1) != 0 ? _first.Count : 0) + ((_mask & 2) != 0 ? _second.Count : 0);
    public int SheetCount => _sheets.VisibleInstanceCount;

    public override void _Ready()
    {
        Name = "Wakes";
        _first = new(this, "Near");
        _second = new(this, "Far");
        _sheets.Mesh = Sheet();
        _sheets.InstanceCount = WakeHistory.Sheets;
        _sheets.VisibleInstanceCount = 0;
        AddChild(new MultiMeshInstance3D
        {
            Name = "Sheets", Multimesh = _sheets, CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
            CustomAabb = new Aabb(Vector3.One * -50000, Vector3.One * 100000),
            MaterialOverride = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/splash.gdshader"), RenderPriority = 1 }
        });
        Reset();
    }

    // Four strips along a stroke: the sheet to the right and to the left, and the
    // jet behind as an arch and as the curtain that hangs below it. X runs along
    // the stroke, Y from the foot of a sheet to its lip, Z tells the strips apart.
    private static ArrayMesh Sheet()
    {
        const int Rows = 4;
        var vertices = new List<Vector3>();
        var indices = new List<int>();
        foreach (float strip in new[] { -1f, 1f, 0f, 2f })
            for (int row = 0; row <= Rows; row++)
            {
                if (row > 0) foreach (int i in new[] { -2, -1, 0, -1, 1, 0 }) indices.Add(vertices.Count + i);
                vertices.Add(new(0, row / (float)Rows, strip));
                vertices.Add(new(1, row / (float)Rows, strip));
            }
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = vertices.ToArray();
        arrays[(int)Mesh.ArrayType.Index] = indices.ToArray();
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return mesh;
    }

    /// <summary>Lets a water surface show the wakes. Call again for a new shader.</summary>
    internal void Bind(ShaderMaterial surface)
    {
        if (!_surfaces.Contains(surface)) _surfaces.Add(surface);
        surface.SetShaderParameter("wake_scale", Density / Side);
        surface.SetShaderParameter("wake_a", _first.Texture);
        surface.SetShaderParameter("wake_b", _second.Texture);
        surface.SetShaderParameter(Centers, _centers);
        surface.SetShaderParameter(Mask, _mask);
    }

    internal void Reset()
    {
        _history.Clear();
        _displayed = double.NegativeInfinity;
        _sheets.VisibleInstanceCount = 0;
        Show(_centers, 0);
    }

    private void Show(Vector4 centers, int mask)
    {
        if (centers == _centers && mask == _mask) return;
        (_centers, _mask) = (centers, mask);
        foreach (var surface in _surfaces)
        {
            surface.SetShaderParameter(Centers, centers);
            surface.SetShaderParameter(Mask, mask);
        }
    }

    // Sample after physics, before presentation interpolation. The fixed cadence
    // also covers low render rates and both split layouts.
    internal void Capture(RideGame game)
    {
        if (!_history.Due(game.sand.clock)) return;
        for (int i = 0; i < game.active; ++i)
            _history.Sample(game.riders[i].As<Machine>().physics, game.sand.soil, i);
        if (!game.session.playing) return;
        if (game.session is RoomRide room)
        {
            long now = (long)Time.GetTicksMsec();
            int slot = game.active;
            foreach (var pair in room.peers)
            {
                var peer = pair.Value.As<RoomRider>();
                if (now - peer.seen <= 220) _history.Sample(peer.model.physics, game.sand.soil, slot);
                ++slot;
            }
        }
        else if (game.session.remote is { } other) _history.Sample(other.physics, game.sand.soil, 1);
    }

    // Both eyes use one map when they are close. Move it in whole texels so the
    // waves keep still as it follows a camera.
    internal void Sync(RideGame game, double time)
    {
        Span<Vector2> eyes = stackalloc Vector2[2];
        int pages = 0;
        for (int i = 0; i < game.active && i < game.cameras.Count; ++i)
        {
            var camera = game.cameras[i].As<Camera3D>();
            var ahead = -camera.GlobalBasis.Z;
            eyes[pages++] = new Vector2(camera.Position.X + 24 * ahead.X, camera.Position.Z + 24 * ahead.Z);
        }
        if (pages == 2 && eyes[0].DistanceSquaredTo(eyes[1]) < 48 * 48)
        {
            eyes[0] = (eyes[0] + eyes[1]) * .5f;
            pages = 1;
        }
        var a = pages > 0 ? eyes[0].Snapped(8) : default;
        var b = pages > 1 ? eyes[1].Snapped(8) : default;
        var centers = new Vector4(a.X, a.Y, b.X, b.Y);
        if (_displayed == time && centers == _centers) return;
        _displayed = time;
        int mask = pages > 0 && _first.Draw(_history, time, a) ? 1 : 0;
        if (pages > 1 && _second.Draw(_history, time, b)) mask |= 2;
        Show(centers, mask);
        int sheets = _history.Throw(time, _flight);
        if (sheets > 0) _sheets.Buffer = _flight;
        _sheets.VisibleInstanceCount = sheets;
    }
}
