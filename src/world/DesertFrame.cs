using Godot;
using Slipcrest.Rendering.Effects;

namespace Slipcrest.Runtime;

/// <summary>Reusable instance poses for a single displayed or recorded frame.</summary>
internal sealed class DesertFrame
{
    internal static readonly string[] Species =
        ["oryx", "bird", "wing", "hand", "perch", "legs", "balloon0", "balloon1", "balloon2", "tumbleweed"];
    // The bones of the oryx bend its skin and have no mesh of their own.
    private static readonly string[] Groups = [.. Species, "neck", "upper", "shin"];
    private static readonly Dictionary<string, int> Slots =
        Groups.Select((key, i) => (key, i)).ToDictionary(entry => entry.key, entry => entry.i);

    private readonly List<Transform3D>[] _groups = Array.ConvertAll(Groups, _ => new List<Transform3D>());
    internal readonly SprayBatch.Rows Dust = new();

    internal void Clear()
    {
        foreach (var batch in _groups) batch.Clear();
        Dust.Count = 0;
    }

    internal void Add(string key, Transform3D pose) => _groups[Slots[key]].Add(pose);

    internal void CopyFrom(DesertFrame source)
    {
        for (int i = 0; i < _groups.Length; i++)
        {
            _groups[i].Clear();
            _groups[i].AddRange(source._groups[i]);
        }
        Dust.CopyFrom(source.Dust);
    }

    internal void Draw(MultiMesh[] meshes, SprayBatch airborne)
    {
        for (int slot = 0; slot < Species.Length; slot++)
        {
            var poses = _groups[slot];
            var mesh = meshes[slot];
            if (poses.Count > mesh.InstanceCount) mesh.InstanceCount = poses.Count * 2;
            for (int i = 0; i < poses.Count; i++)
                mesh.SetInstanceTransform(i, poses[i]);
            mesh.VisibleInstanceCount = poses.Count;
        }
        DesertFauna.Bend(_groups[Slots["oryx"]], _groups[Slots["neck"]], _groups[Slots["upper"]], _groups[Slots["shin"]]);
        airborne.Show(Dust);
    }

#if DEBUG
    internal Godot.Collections.Dictionary Snapshot()
    {
        var result = new Godot.Collections.Dictionary();
        for (int i = 0; i < _groups.Length; i++)
        {
            if (_groups[i].Count == 0) continue;
            var poses = new Godot.Collections.Array();
            foreach (var pose in _groups[i]) poses.Add(pose);
            result[Groups[i]] = poses;
        }
        return result;
    }
#endif
}
