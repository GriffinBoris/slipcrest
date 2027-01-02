#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using FileAccess = Godot.FileAccess;
using System.Globalization;
using Slipcrest.Storage;
using Slipcrest.Simulation.Terrain;
using System.Runtime.CompilerServices;

namespace Slipcrest.Runtime;

public partial class TrailStore : RefCounted
{
    public const int MAGIC = 0x53435401;
    public const int KEEP = 8;
    public GArray marks = new GArray();
    private readonly record struct Stamp(int Edits, double Clock, bool Storm, bool Fronts, bool Monsoon, double Offset, int Seed);
    private Stamp? _saved;
    internal bool Published => _saved != null;
    private string _source;
    private static Stamp State(Sand s) => new(s.edits, s.clock, s.storm, s.fronts, s.monsoon, s.sky_offset, s.world_seed);
    private const int CurrentSlot = 0;
    public string directory = "";

    public TrailStore() { }
    public TrailStore(string profile)
    {
        // Tracks of the desert stay where they were, in "-tracks". They are heights
        // over another bed and must never open on this one.
        directory = System.IO.Path.ChangeExtension(profile, null) + "-island";
    }

    public static TrailStore Create(string profile) => new(profile);
    public string path_for(int slot)
    {
        return directory.PathJoin(string.Format(CultureInfo.InvariantCulture, "{0:D6}.sct", slot));
    }

    // Reuse the compressed bytes of unchanged resident patches between
    // pauses. An eviction or reset drops the key along with its three images.
    // Share the budget across sparse sand and dense tracks. A per-patch
    // cutoff would compress large patches twice on every pause.
    private readonly ConditionalWeakTable<SandSimulation.Patch, byte[]> _blocks = new();

    private int _remaining;
    private void BeginEncoding(SandSimulation sand)
    {
        Invalidate(sand);
        _remaining = 16 << 20;
        foreach (var block in _blocks) _remaining -= block.Value.Length;
    }

    internal void Invalidate(SandSimulation sand)
    {
        if (_saved == null) return;
        foreach (var entry in sand.Dirty)
            if (sand.Tiles.ContainsKey(entry.Key))
                _blocks.Remove(sand.Inspect(entry.Key.AsVector2I()));
    }

    private byte[] Encode(SandSimulation sand, Vector2I key)
    {
        var patch = sand.Inspect(key);
        if (_blocks.TryGetValue(patch, out var cached)) return cached;
        var data = sand.EncodedPatch(key);
        if (Interlocked.Add(ref _remaining, -data.Length) >= 0) _blocks.Add(patch, data);
        return data;
    }

    // The solo world is stationary while paused. Prepare resident blocks a
    // few at a time. Resume, teardown and explicit saves finish immediately
    // through the same atomic writer, even if some blocks are still missing.
    private readonly Queue<Vector2I> _pending = new();
    internal bool Pending => _pending.Count != 0;

    internal bool BeginPause(SandSimulation sand)
    {
        BeginEncoding(sand);
        _pending.Clear();
        foreach (var key in sand.Tiles.Keys) _pending.Enqueue(key.AsVector2I());
        return Pending;
    }

    internal bool PrepareBatch(SandSimulation sand)
    {
        ulong until = Time.GetTicksUsec() + 2000;
        for (int i = 0; i < 12 && _pending.TryDequeue(out var key); ++i)
        {
            if (_remaining <= 0) { _pending.Clear(); break; }
            Encode(sand, key);
            if (Time.GetTicksUsec() >= until) break;
        }
        return !Pending;
    }

    public bool save(Sand world, GArray anchors)
    {
        _pending.Clear();
        if (_saved == State(world) && marks.RecursiveEqual(anchors))
        {
            return true;
        }
        if (_saved == null && _source == null && State(world) == default &&
            world.tiles.Count == 0 && world.archived.Count == 0 && anchors.Count == 0) return true;
        var sand = world.soil;
        BeginEncoding(sand);
        if (!TrailArchive.Save(path_for(CurrentSlot), MAGIC, CurrentSlot, sand, anchors, KEEP, key => Encode(sand, key), _source))
        {
            _blocks.Clear();
            return false;
        }
        _saved = State(world);
        marks = anchors.Duplicate(true);
        return true;
    }

    // An older profile names the last archive it rode. Read that file once
    // against the fixed survey and write subsequent edits to the current slot.
    public bool restore(Sand world) => restore(world, CurrentSlot);
    public bool restore(Sand world, int slot)
    {
        _pending.Clear();
        _blocks.Clear();
        _saved = null;
        _source = null;
        marks.Clear();
        string path = path_for(slot);
        if (!FileAccess.FileExists(path))
        {
            return true;
        }
        GArray restored = TrailArchive.Restore(path, (uint)MAGIC, (uint)slot, world.soil);
        if (restored == null)
        {
            return false;
        }
        world.revision += 1;
        marks = restored;
        if (slot == CurrentSlot) _saved = State(world);
        else _source = path;
        return true;
    }
}
