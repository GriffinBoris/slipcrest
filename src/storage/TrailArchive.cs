using Godot;
using Slipcrest.Simulation.Terrain;
using FileAccess = Godot.FileAccess;
using GArray = Godot.Collections.Array;
using static Godot.FileAccess.CompressionMode;

namespace Slipcrest.Storage;

/// <summary>Version-one .sct stream. Publish only after every chunk has reached disk.</summary>
public partial class TrailArchive : RefCounted
{
    private const int HeaderLimit = 16 << 20;

    private static bool Write(FileAccess file, int raw, byte[] compressed)
    {
        return compressed.Length > 0 && file.Store32((uint)raw) && file.Store32((uint)compressed.Length)
            && file.Store32(unchecked((uint)GD.Hash(compressed))) && file.StoreBuffer(compressed);
    }

    public static bool Block(FileAccess file, byte[] data) => Write(file, data.Length, GD.Compress(data, Zstd));

    private static byte[]? Read(FileAccess file, uint raw, int maxRaw)
    {
        if (raw < 1 || raw > maxRaw || file.GetPosition() + 8 > file.GetLength()) return null;
        uint length = file.Get32();
        uint hash = file.Get32();
        if (length < 1 || length > maxRaw + 4096 || file.GetPosition() + length > file.GetLength()) return null;
        var bytes = file.GetBuffer(length);
        return bytes.Length == length && unchecked((uint)GD.Hash(bytes)) == hash ? bytes : null;
    }

    private static bool Stage(string path, uint magic, uint seed, SandSimulation sand, GArray anchors, Func<Vector2I, byte[]> encode)
    {
        // Preserve the eviction order. Cold layers are already Zstd blocks.
        using var keys = new GArray();
        foreach (var key in sand.Archived.Keys) keys.Add(key);
        foreach (var key in sand.Tiles.Keys) keys.Add(key);
        byte[] info = sand.Capture(anchors, keys);
        if (info.Length > HeaderLimit) return false;
        using var file = FileAccess.Open(path, FileAccess.ModeFlags.Write);
        if (file == null) return false;
        if (!file.Store32(magic) || !file.Store32(seed) || !Block(file, info)) return false;
        // Pausing after a long ride can leave many live tiles to compress.
        // Keep the simulation stopped and the file ordered. Only workers
        // reading distinct resident images run together, in bounded batches.
        int cold = sand.Archived.Count;
        for (int i = 0; i < cold; ++i)
        {
            var key = keys[i].AsVector2I();
            if (!Write(file, sand.PatchBytes(key), sand.EncodedPatch(key))) return false;
            if (file.GetError() != Error.Ok) return false;
        }
        const int batch = 16;
        var tiles = new Vector2I[batch];
        var buffers = new byte[batch][];
        for (int start = cold; start < keys.Count; start += batch)
        {
            int count = Math.Min(batch, keys.Count - start);
            for (int i = 0; i < count; ++i) tiles[i] = keys[start + i].AsVector2I();
            Parallel.For(0, count, new ParallelOptions { MaxDegreeOfParallelism = 4 },
                i => buffers[i] = encode(tiles[i]));
            for (int i = 0; i < count; ++i)
            {
                if (!Write(file, sand.PatchBytes(tiles[i]), buffers[i])) return false;
                if (file.GetError() != Error.Ok) return false;
            }
        }
        file.Flush();
        return file.GetError() == Error.Ok;
    }

    public static bool Save(string location, uint magic, uint seed, SandSimulation sand, GArray anchors, int keep) =>
        Save(location, magic, seed, sand, anchors, keep, sand.EncodedPatch);

    internal static bool Save(string location, uint magic, uint seed, SandSimulation sand, GArray anchors, int keep,
        Func<Vector2I, byte[]> encode, string? preserve = null)
    {
        string path = ProjectSettings.GlobalizePath(location);
        string folder = path.GetBaseDir();
        if (DirAccess.MakeDirRecursiveAbsolute(folder) != Error.Ok) return false;
        string stage = path + ".tmp";
        if (!Stage(stage, magic, seed, sand, anchors, encode) || DirAccess.RenameAbsolute(stage, path) != Error.Ok)
        {
            if (FileAccess.FileExists(stage)) DirAccess.RemoveAbsolute(stage);
            return false;
        }
        if (keep > 0) Prune(location, keep, preserve);
        return true;
    }

    internal static void Prune(string location, int keep, string? backup = null)
    {
        string path = ProjectSettings.GlobalizePath(location);
        string folder = path.GetBaseDir();
        if (backup != null) backup = ProjectSettings.GlobalizePath(backup);
        // Only the six-digit trail names in this profile are eligible for rotation.
        var old = new List<(string Path, ulong Time)>();
        foreach (string name in DirAccess.GetFilesAt(folder))
        {
            if (name.Length != 10 || !name.EndsWith(".sct", StringComparison.Ordinal) ||
                name.AsSpan(0, 6).ContainsAnyExceptInRange('0', '9')) continue;
            string item = folder.PathJoin(name);
            if (item != path && item != backup) old.Add((item, FileAccess.GetModifiedTime(item)));
        }
        old.Sort((a, b) => b.Time.CompareTo(a.Time));
        for (int i = Math.Max(0, keep - (backup == null ? 1 : 2)); i < old.Count; i++) DirAccess.RemoveAbsolute(old[i].Path);
    }

    public static GArray? Restore(string path, uint magic, uint seed, SandSimulation sand)
    {
        using var file = FileAccess.Open(path, FileAccess.ModeFlags.Read);
        if (file == null || file.GetLength() < 20 || file.Get32() != magic || file.Get32() != seed) return null;
        uint size = file.Get32();
        var header = Read(file, size, HeaderLimit);
        if (header == null) return null;
        var raw = GD.Decompress(header, (int)size, Zstd);
        var saved = new SandSimulation.Checkpoint();
        if (raw.Length != size || !saved.Parse(raw, sand.MaxTiles, sand.MaxResident)) return null;

        var seen = new HashSet<Vector2I>();
        int cold = Math.Max(0, saved.Keys.Count - sand.ResidentLimit);
        foreach (var value in saved.Keys)
        {
            if (value.VariantType != Variant.Type.Vector2I || file.GetPosition() + 4 > file.GetLength()) return null;
            var key = value.AsVector2I();
            if (!seen.Add(key)) return null;
            uint count = file.Get32();
            if (count is not (SandSimulation.Legacy or SandSimulation.Block)) return null;
            var block = Read(file, count, (int)count);
            if (block == null) return null;
            var layer = GD.Decompress(block, (int)count, Zstd);
            if (layer.Length != count) return null;
            if (saved.Archived.Count < cold)
            {
                saved.Bytes += block.Length;
                if (saved.Bytes > sand.MaxColdBytes) return null;
                saved.Archived.Add((key, block, count == SandSimulation.Legacy, SandSimulation.Relief(layer)));
            }
            else saved.Patches.Add(SandSimulation.Decode(key, layer, false));
        }
        if (file.GetPosition() != file.GetLength()) return null;
        sand.Install(saved);
        return saved.Marks;
    }
}
