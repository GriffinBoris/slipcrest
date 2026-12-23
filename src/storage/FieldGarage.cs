using Godot;
using FileAccess = Godot.FileAccess;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace Slipcrest.Storage;

/// <summary>The district workshop and the remote build parser use one set of limits.</summary>
public partial class FieldGarage : RefCounted
{
    private static readonly int[] Counts = [7, 8, 8, 5, 5, 3, 3, 3, 5, 1];
    public GArray Builds { get; private set; } = new();
    public int Selected { get; set; }
    public string Storage { get; set; } = "";
    public bool Dirty { get; set; }
    public bool SaveError { get; private set; }
    public double Record { get; private set; }

    public FieldGarage()
    {
        for (int i = 0; i < Counts[0]; ++i) Builds.Add(Stock(i));
    }

    private static GArray Stock(int model) => model == 6
        ? new GArray { 6, 3, 3, 1, 0, 1, 1, 0, 1, 0 }
        : new GArray { model, 3, 3, 0, 0, 0, 0, 0, 0, 0 };

    private static bool Numeric(Variant v) => v.VariantType is Variant.Type.Int or Variant.Type.Float;
    private static bool Index(Variant v, int limit) =>
        Numeric(v) && v.AsDouble() >= 0 && v.AsDouble() < limit && v.AsDouble() == v.AsInt32();

    public static bool Valid(GArray build)
    {
        if (build.Count != Counts.Length) return false;
        for (int i = 0; i < build.Count; i++)
            if (!Index(build[i], Counts[i])) return false;
        return true;
    }

    public void Edit(int row, int delta)
    {
        if ((uint)row >= Counts.Length) return;
        Dirty = true;
        if (row == 0) Selected = Mathf.PosMod(Selected + delta, Counts[0]);
        else if (row == Counts.Length - 1) Builds[Selected] = Stock(Selected);
        else
        {
            var entry = Builds[Selected].AsGodotArray();
            entry[row] = Mathf.PosMod(entry[row].AsInt32() + delta, Counts[row]);
        }
    }

    public bool Restore(string path)
    {
        Storage = path;
        if (!FileAccess.FileExists(path)) return false;
        using var file = FileAccess.Open(path, FileAccess.ModeFlags.Read);
        if (file == null || file.GetLength() > 4096) return false;
        using var json = new Json();
        if (json.Parse(file.GetAsText()) != Error.Ok || json.Data.VariantType != Variant.Type.Dictionary) return false;
        var doc = json.Data.AsGodotDictionary();
        if (!doc.TryGetValue("version", out var version) || !Numeric(version) || version.AsDouble() != 1 ||
            !doc.TryGetValue("garage", out var raw) || raw.VariantType != Variant.Type.Array ||
            !doc.TryGetValue("selected", out var selected) || !Index(selected, Counts[0])) return false;
        var values = raw.AsGodotArray();
        if (values.Count != Counts[0]) return false;
        var converted = new GArray();
        for (int i = 0; i < values.Count; i++)
        {
            if (values[i].VariantType != Variant.Type.Array) return false;
            var row = values[i].AsGodotArray();
            if (!Valid(row) || row[0].AsInt32() != i) return false;
            var entry = new GArray();
            foreach (var item in row) entry.Add(item.AsInt32());
            converted.Add(entry);
        }
        Builds = converted;
        Selected = selected.AsInt32();
        Record = doc.TryGetValue("mx", out var best) && Numeric(best) && best.AsDouble() is > 0 and < 86400
            ? best.AsDouble() : 0;
        SaveError = Dirty = false;
        return true;
    }

    public bool Save(double best)
    {
        if (Storage.Length == 0 || !Dirty) return true;
        var path = ProjectSettings.GlobalizePath(Storage);
        string stage = path + ".tmp";
        SaveError = true;
        using var data = new GDictionary { ["version"] = 1, ["garage"] = Builds, ["selected"] = Selected, ["mx"] = best };
        using (var file = FileAccess.Open(stage, FileAccess.ModeFlags.Write))
        {
            if (file == null) return false;
            file.StoreString(Json.Stringify(data));
            file.Flush();
            if (file.GetError() != Error.Ok) return false;
        }
        if (DirAccess.RenameAbsolute(stage, path) != Error.Ok) return false;
        Record = best;
        SaveError = Dirty = false;
        return true;
    }
}
