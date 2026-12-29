using Godot;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Rendering.Effects;

/// <summary>One reusable replay slot. Each rider owns a fan, both see the same moving banks.</summary>
public partial class ReplayParticles : RefCounted
{
    private readonly SprayBuffer _core = new(), _dust = new(), _grit = new();
    private readonly List<SpraySnapshot> _wheels = new(2);

    private int _riders;
    public int Count(int slot) => (uint)slot < _riders ? _wheels[slot].Count : 0;

    public void Capture(SprayFrame core, SprayFrame dust, SprayFrame grit, GArray plumes)
    {
        _riders = plumes.Count;
        _core.CopyFrom(core.Buffer);
        _dust.CopyFrom(dust.Buffer);
        _grit.CopyFrom(grit.Buffer);
        for (int i = 0; i < plumes.Count; i++)
        {
            if (i >= _wheels.Count) _wheels.Add(new());
            plumes[i].As<WheelSpray>().Capture(_wheels[i]);
        }
    }

    public void Display(MultiMesh core, MultiMesh dust, MultiMesh grit, GArray plumes)
    {
        _core.draw(core);
        _dust.draw(dust);
        _grit.draw(grit);
        for (int i = 0; i < plumes.Count; i++)
            plumes[i].As<WheelSpray>().Display(_wheels[i]);
    }
}

// Nine floats per recorded packet. Grow in small blocks so the 12-second
// replay retains neither full-size GPU buffers nor per-frame allocations.
internal sealed class SpraySnapshot
{
    internal readonly record struct Packet(Vector3 Position, Vector3 Velocity, float Size, float Moisture, float Age, bool Water = false);
    internal Packet[] Packets = [];
    internal readonly SprayBuffer Dust = new();
    internal double Lifetime;
    internal int Count;
}
