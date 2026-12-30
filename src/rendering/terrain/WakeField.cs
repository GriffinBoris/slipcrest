using Godot;
using Slipcrest.Runtime;

namespace Slipcrest.Rendering.Terrain;

/// <summary>Accumulate the last eight seconds of wakes in one additive
/// draw. This work is independent of the render resolution and frame rate.</summary>
internal sealed class WakeField
{
    private readonly SubViewport _field;
    private readonly MultiMesh _batch;
    private readonly float[] _buffer = new float[WakeHistory.Batch * WakeHistory.Stride];
    private readonly Vector2I _size;
    private readonly float _pitch;
    internal Texture2D Texture { get; }

    internal WakeField(Node owner, string name, Vector2I size, float pixelsPerMetre)
    {
        _size = size;
        _pitch = pixelsPerMetre;
        _field = new SubViewport
        {
            Name = name,
            Disable3D = true,
            TransparentBg = true,
            UseHdr2D = true,
            Size = size,
            RenderTargetUpdateMode = SubViewport.UpdateMode.Disabled
        };
        owner.AddChild(_field);
        _batch = new MultiMesh
        {
            TransformFormat = MultiMesh.TransformFormatEnum.Transform2D,
            UseColors = true,
            UseCustomData = true,
            Mesh = new QuadMesh { Size = Vector2.One },
            InstanceCount = WakeHistory.Batch,
            VisibleInstanceCount = 0,
            CustomAabb = new Aabb(-Vector3.One, new(size.X + 2, size.Y + 2, 2))
        };
        _field.AddChild(new MultiMeshInstance2D
        {
            Multimesh = _batch,
            Material = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/wake_field.gdshader") }
        });
        // A zero-energy stamp compiles the additive pass before first contact.
        _batch.SetInstanceTransform2D(0, Transform2D.Identity);
        _batch.SetInstanceColor(0, new Color(0, 1, 1, 0));
        _batch.SetInstanceCustomData(0, new Color(0, 0, 0, 0));
        _batch.VisibleInstanceCount = 1;
        _field.RenderTargetUpdateMode = SubViewport.UpdateMode.Once;
        Texture = _field.GetTexture();
    }

    // Use the physical tick clock for replay. The room's sky offset is
    // needed only to locate the moving surface at the time of impact.
    internal static void Capture(WakeHistory history, RideGame game)
    {
        if (!history.Due(game.sand.clock)) return;
        for (int i = 0; i < game.active; ++i)
            history.Sample(game.riders[i].As<Machine>().physics, game.sand.soil);
        if (!game.session.playing) return;
        if (game.session is RoomRide room)
        {
            long now = (long)Time.GetTicksMsec();
            foreach (var pair in room.peers)
            {
                var peer = pair.Value.As<RoomRider>();
                if (now - peer.seen <= 220) history.Sample(peer.model.physics, game.sand.soil);
            }
        }
        else if (game.session.remote is { } other) history.Sample(other.physics, game.sand.soil);
    }

    internal int Draw(WakeHistory history, double time, Vector2 center)
    {
        int count = history.Write(time, _buffer, center, _size, _pitch);
        if (count == 0) return 0;
        _batch.VisibleInstanceCount = count;
        _batch.Buffer = _buffer;
        _field.RenderTargetUpdateMode = SubViewport.UpdateMode.Once;
        return count;
    }
}
