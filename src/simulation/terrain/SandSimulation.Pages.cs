using Godot;
using System.Runtime.InteropServices;
using GMap = Godot.Collections.Dictionary;
using Layers = Godot.Collections.Array<Godot.Image>;
using Compression = Godot.FileAccess.CompressionMode;

namespace Slipcrest.Simulation.Terrain;

public partial class SandSimulation
{
    private const int Side = SoilGrid.Side;
    internal const int Cells = Side * Side, Legacy = Cells * 5, Block = Cells * 9, AllEdges = 7;
    private int _maxTiles, _maxColdBytes;
    private readonly Dictionary<Vector2I, Patch> _resident = new();
    private readonly List<Patch> _lanes = new();
    private readonly record struct ColdPatch(Vector2I Key, int Bytes, float Relief);
    private readonly LinkedList<ColdPatch> _age = new();
    private readonly Dictionary<Vector2I, LinkedListNode<ColdPatch>> _cold = new();
    private readonly HashSet<Vector2I> _legacy = new();

    // The script and renderer see these same images. Only GetTile hands
    // out a writable image, after invalidating the CPU sampling cache.
    public GMap Tiles { get; } = new();
    public GMap Packing { get; } = new();
    public GMap Substrate { get; } = new();
    public GMap Archived { get; } = new();
    public GMap Dirty { get; } = new();
    public long Edits { get; private set; }
    public long ColdBytes { get; private set; }
    public int ResidentLimit { get; set; }
    internal int MaxTiles => _maxTiles;
    internal int MaxColdBytes => _maxColdBytes;
    internal int MaxResident { get; private set; }
    public int ResidentCount => _resident.Count;

    internal sealed class Patch(Vector2I key, Image height, Image pressure, Image below, bool temporary = false)
    {
        internal readonly Vector2I Key = key;
        internal readonly Image Height = height, Pressure = pressure, Below = below;
        internal readonly bool Temporary = temporary;
        internal double Stamp, Exposure;
        internal int Strip;

        internal void ReleaseTemporary()
        {
            if (!Temporary) return;
            Height.Dispose();
            Pressure.Dispose();
            Below.Dispose();
        }
    }

    public void Limits(int resident, int tiles, int bytes)
    {
        MaxResident = ResidentLimit = resident;
        _maxTiles = tiles;
        _maxColdBytes = bytes;
    }

    private void ClearPages()
    {
        _resident.Clear();
        _lanes.Clear();
        _shore.Clear();
        _cold.Clear();
        _age.Clear();
        _legacy.Clear();
        Tiles.Clear();
        Packing.Clear();
        Substrate.Clear();
        Archived.Clear();
        Dirty.Clear();
        Edits = _settled = ColdBytes = 0;
        Lane = LocalLane = 0;
        Slid = Blown = 0;
    }

    public int PatchBytes(Vector2I key) => _legacy.Contains(key) ? Legacy : Block;

    public byte[] EncodedPatch(Vector2I key)
    {
        if (_cold.ContainsKey(key)) return Archived[key].AsByteArray();
        return GD.Compress(Raw(_resident[key]), Compression.Zstd);
    }

    private static byte[] Raw(Patch patch)
    {
        byte[] raw = GC.AllocateUninitializedArray<byte>(Block);
        patch.Height.GetData().CopyTo(raw, 0);
        patch.Pressure.GetData().CopyTo(raw, 4 * Cells);
        patch.Below.GetData().CopyTo(raw, Legacy);
        return raw;
    }

    internal static float Relief(byte[] raw)
    {
        float peak = 0;
        foreach (float h in MemoryMarshal.Cast<byte, float>(raw.AsSpan(0, 4 * Cells)))
            peak = Math.Max(peak, Math.Abs(h));
        return peak;
    }

    internal static Patch Decode(Vector2I key, byte[] raw, bool temporary)
    {
        var height = Image.CreateFromData(Side, Side, false, Image.Format.Rf, raw[..(4 * Cells)]);
        var pressure = Image.CreateFromData(Side, Side, false, Image.Format.R8, raw[(4 * Cells)..Legacy]);
        var below = raw.Length == Legacy ? Image.CreateEmpty(Side, Side, false, Image.Format.Rgh)
            : Image.CreateFromData(Side, Side, false, Image.Format.Rgh, raw[Legacy..]);
        return new Patch(key, height, pressure, below, temporary);
    }

    private static Layers View(Patch patch) => new() { patch.Height, patch.Pressure, patch.Below };
    public static Layers Images(byte[] raw) => View(Decode(default, raw, false));

    private Patch DecodeCold(Vector2I key, byte[] bytes, bool temporary) =>
        Decode(key, GD.Decompress(bytes, PatchBytes(key), Compression.Zstd), temporary);

    // A camera or wheel query must never change the eviction or wind order.
    internal bool HasPatch(Vector2I key) => _resident.ContainsKey(key) || _cold.ContainsKey(key);

    internal Patch? Inspect(Vector2I key)
    {
        if (_resident.TryGetValue(key, out var patch)) return patch;
        return _cold.ContainsKey(key) ? DecodeCold(key, Archived[key].AsByteArray(), true) : null;
    }

    public Layers ReadPatch(Vector2I key) => Inspect(key) is { } patch ? View(patch) : new();

    private void Register(Patch patch)
    {
        var key = patch.Key;
        patch.Stamp = Clock + FreshTime;
        patch.Exposure = Exposure(key);
        double x = (key.X + .5) * Side * Pitch, z = (key.Y + .5) * Side * Pitch;
        // The strip between the lowest trough and the highest run-up.
        if (_surface != null && Island.Height(x, z) is > -2.4 and < 2.4 && Island.Inland(x, z) < 330) _shore.Add(patch);
        _resident.Add(key, patch);
        _lanes.Add(patch);
        Tiles[key] = patch.Height;
        Packing[key] = patch.Pressure;
        Substrate[key] = patch.Below;
    }

    private void Archive(Vector2I key, byte[] block, float relief)
    {
        _cold.Add(key, _age.AddLast(new ColdPatch(key, block.Length, relief)));
        Archived[key] = block;
        ColdBytes += block.Length;
    }

    private void RemoveCold(Vector2I key)
    {
        var node = _cold[key];
        ColdBytes -= node.Value.Bytes;
        _age.Remove(node);
        _cold.Remove(key);
        _legacy.Remove(key);
        Archived.Remove(key);
    }

    private void MakeRoom()
    {
        if (_lanes.Count < Math.Max(1, ResidentLimit)) return;
        var first = _lanes[0].Key;
        _grid.Invalidate(first);
        var raw = Raw(_lanes[0]);
        Archive(first, GD.Compress(raw, Compression.Zstd), Relief(raw));
        _shore.Remove(_lanes[0]);
        _lanes.RemoveAt(0);
        _resident.Remove(first);
        Tiles.Remove(first);
        Packing.Remove(first);
        Substrate.Remove(first);
        while (_age.First is { } oldest && (ColdBytes > _maxColdBytes || _lanes.Count + _cold.Count >= _maxTiles))
        {
            // Prefer faded tracks among the oldest pages. Never decompress
            // a candidate or scan the entire archive under memory pressure.
            var victim = oldest.Value;
            var node = oldest;
            for (int i = 1; i < 16 && node.Next != null; i++)
            {
                node = node.Next;
                if (node.Value.Relief < victim.Relief) victim = node.Value;
            }
            var key = victim.Key;
            _grid.Invalidate(key);
            RemoveCold(key);
            // A paused online ride still evicts patches. Invalidate the
            // whole view on resume instead of retaining every departed key.
            if (Stream != null && Dirty.Count >= _maxTiles)
            {
                Dirty.Clear();
                Owner.revision++;
            }
            Dirty[key] = AllEdges;
        }
    }

    internal Patch Acquire(Vector2I key, out bool fresh)
    {
        fresh = false;
        if (_resident.TryGetValue(key, out var patch)) return patch;
        if (_cold.ContainsKey(key))
        {
            byte[] bytes = Archived[key].AsByteArray();
            patch = DecodeCold(key, bytes, false);
            RemoveCold(key);
        }
        else
        {
            fresh = true;
            patch = new(key, Image.CreateEmpty(Side, Side, false, Image.Format.Rf),
                Image.CreateEmpty(Side, Side, false, Image.Format.R8), Image.CreateEmpty(Side, Side, false, Image.Format.Rgh));
        }
        MakeRoom();
        Register(patch);
        return patch;
    }

    internal void Commit(Vector2I key, int edges, int writes)
    {
        if (Dirty.TryGetValue(key, out var previous)) edges |= previous.AsInt32();
        Dirty[key] = edges;
        Edits += writes;
    }

    public Image GetTile(Vector2I key, int edges)
    {
        _grid.Invalidate(key);
        Commit(key, edges, 1);
        return Acquire(key, out _).Height;
    }
}
