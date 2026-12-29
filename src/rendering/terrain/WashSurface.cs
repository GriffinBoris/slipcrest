using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

/// <summary>One shared world-space surface. Each view reads its own opaque
/// depth buffer for the current shoreline, including freshly cut tracks.</summary>
public partial class WashSurface : MeshInstance3D
{
    private readonly Vector4[] _wakes = new Vector4[10];
    private readonly ShaderMaterial _material = new();
    private int _count;

    public override void _Ready()
    {
        Position = new(Wash.X, Wash.Level, Wash.Z);
        Mesh = new PlaneMesh { Size = new(2 * Wash.Radius, (float)(2 * Wash.Radius / Wash.Aspect)) };
        CastShadow = ShadowCastingSetting.Off;
        _material.Shader = GD.Load<Shader>("res://shaders/wash.gdshader");
        MaterialOverride = _material;
        VisibilityRangeEnd = 1400;
    }

    private void AddWake(Machine? rider)
    {
        if (rider == null || _count >= _wakes.Length || rider.v.LengthSquared() < .25f) return;
        foreach (var wheel in rider.physics.Wheels)
        {
            var at = wheel.hit;
            if (!wheel.contact || Wash.Sample(at.X, at.Z, at.Y + wheel.sink).Depth < .015) continue;
            var p = rider.p - Position;
            _wakes[_count++] = new(p.X, p.Z, rider.v.X, rider.v.Z);
            break;
        }
    }

    public void Sync(RideGame game, bool watching)
    {
        int previous = _count;
        _count = 0;
        bool nearby = watching;
        for (int i = 0; i < game.active; i++)
        {
            var rider = game.riders[i].As<Machine>();
            if (Position.DistanceSquaredTo(rider.p) > 400 * 400) continue;
            nearby = true;
            AddWake(rider);
        }
        if (!nearby && previous == 0) return;
        if (nearby && game.session.playing)
        {
            if (game.session is RoomRide room)
            {
                foreach (var pair in room.peers) AddWake(pair.Value.As<RoomRider>().model);
            }
            else AddWake(game.session.remote);
        }
        if (previous != _count) _material.SetShaderParameter("wake_count", _count);
        if (_count > 0) _material.SetShaderParameter("wakes", _wakes);
        _material.SetShaderParameter("seconds", game.sand.clock);
    }
}
