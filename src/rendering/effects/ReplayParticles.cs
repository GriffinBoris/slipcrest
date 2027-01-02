using Godot;
using Slipcrest.World;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Rendering.Effects;

/// <summary>One reusable replay slot. Each rider owns a plume, both see the same moving banks.</summary>
public partial class ReplayParticles : RefCounted
{
    private readonly SprayBatch.Rows _dust = new(), _grit = new();
    private readonly List<SpraySnapshot> _wheels = new(2);
    private readonly SprayBatch.Rows[] _wood = [.. Enumerable.Range(0, Deadfall.Shapes).Select(_ => new SprayBatch.Rows())];

    private int _riders;
    public int Count(int slot) => (uint)slot < _riders ? _wheels[slot].Sheets.Count : 0;

    public void Capture(SprayBatch dust, SprayBatch grit, GArray plumes)
    {
        _riders = plumes.Count;
        dust.Save(_dust);
        grit.Save(_grit);
        for (int i = 0; i < plumes.Count; i++)
        {
            if (i >= _wheels.Count) _wheels.Add(new());
            plumes[i].As<WheelSpray>().Capture(_wheels[i]);
        }
    }

    internal void Capture(Deadfall? trees) => trees?.Save(_wood);
    internal void Display(Deadfall? trees) => trees?.Show(_wood);

    public void Display(SprayBatch dust, SprayBatch grit, GArray plumes)
    {
        dust.Show(_dust);
        grit.Show(_grit);
        for (int i = 0; i < plumes.Count; i++) plumes[i].As<WheelSpray>().Display(_wheels[i]);
    }
}

internal sealed class SpraySnapshot
{
    internal WheelSpray.Lay Lay;
    internal readonly SprayBatch.Rows Sheets = new(), Lumps = new(), Water = new(), Falls = new(), Clods = new(), Dust = new();
}
