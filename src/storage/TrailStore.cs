#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using FileAccess = Godot.FileAccess;
using System.Globalization;
using Slipcrest.Storage;

namespace Slipcrest.Runtime;

public partial class TrailStore : RefCounted
{
    public const int MAGIC = 0x53435401;
    public const int KEEP = 8;
    public GArray marks = new GArray();
    public int saved_edits = -1;
    public double saved_at = -1.0;
    public int saved_seed = -1;
    public string directory = "";

    public TrailStore() { }
    public TrailStore(string profile)
    {
        directory = System.IO.Path.ChangeExtension(profile, null) + "-tracks";
    }

    public static TrailStore Create(string profile) => new(profile);
    public string path_for(int seed_value)
    {
        return directory.PathJoin(string.Format(CultureInfo.InvariantCulture, "{0:D6}.sct", seed_value));
    }

    public void _block(FileAccess file, byte[] bytes)
    {
        TrailArchive.Block(file, bytes);
    }

    public bool save(Sand world, GArray anchors)
    {
        if (saved_seed == world.world_seed && saved_edits == world.edits && saved_at == world.clock && marks.RecursiveEqual(anchors))
        {
            return true;
        }
        if (world.tiles.Count == 0 && anchors.Count == 0)
        {
            return true;
        }
        if (!TrailArchive.Save(path_for(world.world_seed), (uint)MAGIC, (uint)world.world_seed, world.soil, anchors, KEEP))
        {
            return false;
        }
        saved_edits = world.edits;
        saved_at = world.clock;
        saved_seed = world.world_seed;
        marks = anchors.Duplicate(true);
        return true;
    }

    public bool restore(Sand world) => RestoreArchive(world, world.world_seed);

    // An older profile names the last archive it rode. Read that file once
    // against the fixed survey and write subsequent edits to the current slot.
    internal bool RestoreArchive(Sand world, int slot)
    {
        saved_seed = -1;
        saved_at = -1.0;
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
        world.sample_air();
        marks = restored;
        saved_seed = slot;
        saved_edits = world.edits;
        saved_at = world.clock;
        return true;
    }
}
