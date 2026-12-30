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
    private int saved_edits = -1;
    private double saved_at = -1.0;
    private const int CurrentSlot = 0;
    public string directory = "";

    public TrailStore() { }
    public TrailStore(string profile)
    {
        directory = System.IO.Path.ChangeExtension(profile, null) + "-tracks";
    }

    public static TrailStore Create(string profile) => new(profile);
    public string path_for(int slot)
    {
        return directory.PathJoin(string.Format(CultureInfo.InvariantCulture, "{0:D6}.sct", slot));
    }

    public bool save(Sand world, GArray anchors)
    {
        if (saved_edits == world.edits && saved_at == world.clock && marks.RecursiveEqual(anchors))
        {
            return true;
        }
        if (world.tiles.Count == 0 && anchors.Count == 0)
        {
            return true;
        }
        if (!TrailArchive.Save(path_for(CurrentSlot), MAGIC, CurrentSlot, world.soil, anchors, KEEP))
        {
            return false;
        }
        saved_edits = world.edits;
        saved_at = world.clock;
        marks = anchors.Duplicate(true);
        return true;
    }

    // An older profile names the last archive it rode. Read that file once
    // against the fixed survey and write subsequent edits to the current slot.
    public bool restore(Sand world) => restore(world, CurrentSlot);
    public bool restore(Sand world, int slot)
    {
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
        saved_edits = slot == CurrentSlot ? world.edits : -1;
        saved_at = world.clock;
        return true;
    }
}
