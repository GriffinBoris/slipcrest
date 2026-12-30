using Godot;
using Slipcrest.Rendering.Effects;

namespace Slipcrest.Runtime;

/// <summary>Reusable instance poses for a single displayed or recorded frame.</summary>
internal sealed class DesertFrame
{
    internal static readonly string[] Species =
        ["oryx", "neck", "upper", "shin", "bird", "wing", "hand", "perch", "legs", "balloon0", "balloon1", "balloon2", "tumbleweed"];
    private static readonly Dictionary<string, int> Slots =
        Species.Select((key, i) => (key, i)).ToDictionary(entry => entry.key, entry => entry.i);

    private readonly List<Transform3D>[] _groups = Array.ConvertAll(Species, _ => new List<Transform3D>());
    internal readonly SprayBuffer Dust = new();

    internal void Clear()
    {
        foreach (var batch in _groups) batch.Clear();
        Dust.Clear();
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

    internal void Draw(MultiMesh[] meshes, MultiMesh airborne)
    {
        for (int slot = 0; slot < _groups.Length; slot++)
        {
            var poses = _groups[slot];
            var mesh = meshes[slot];
            if (poses.Count > mesh.InstanceCount) mesh.InstanceCount = poses.Count * 2;
            for (int i = 0; i < poses.Count; i++)
                mesh.SetInstanceTransform(i, poses[i]);
            mesh.VisibleInstanceCount = poses.Count;
        }
        Dust.draw(airborne);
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
            result[Species[i]] = poses;
        }
        return result;
    }
#endif
}
