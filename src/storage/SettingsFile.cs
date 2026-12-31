using Godot;
using System.Text;

namespace Slipcrest.Storage;

internal static class SettingsFile
{
    private static readonly UTF8Encoding Utf8 = new(false, true);

    internal static bool Parse(ConfigFile config, string text)
    {
        config.Clear();
        if (!string.IsNullOrWhiteSpace(text) && config.Parse(text) == Error.Ok && config.GetSections().Length != 0)
            return true;
        config.Clear();
        return false;
    }

    // Missing files are normal on first launch. Keep a failed parse out of
    // the live settings, even when only the last line was damaged.
    internal static bool Read(string location, Func<string, bool> accept, out bool damaged)
    {
        damaged = false;
        string path = ProjectSettings.GlobalizePath(location);
        foreach (string file in new[] { path, path + ".bak" })
        {
            try
            {
                if (accept(File.ReadAllText(file, Utf8)))
                {
                    damaged = file != path;
                    return true;
                }
            }
            catch (FileNotFoundException) { continue; }
            catch (DirectoryNotFoundException) { continue; }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or DecoderFallbackException) { }
            damaged = true;
        }
        return false;
    }

    internal static bool Save(string location, ConfigFile config, bool preserveOriginal = false)
    {
        using var check = new ConfigFile();
        // A transient read failure can disappear before quit. Preserve that
        // original even if it parses now, outside normal backup rotation.
        return Write(location, config.EncodeToText(), text => !preserveOriginal && Parse(check, text));
    }

    private static void Stage(string path, byte[] data)
    {
        using var file = new FileStream(path, FileMode.Create, System.IO.FileAccess.Write, FileShare.None);
        file.Write(data);
        file.Flush(true);
    }

    // A failed write, flush or rename leaves the active file in place.
    // Never rotate a damaged primary over a usable backup.
    internal static bool Write(string location, string text, Func<string, bool>? valid = null)
    {
        string path = ProjectSettings.GlobalizePath(location);
        try
        {
            Stage(path + ".part", Utf8.GetBytes(text));
            if (valid != null)
            {
                byte[]? old = null;
                try { old = File.ReadAllBytes(path); }
                catch (FileNotFoundException) { }
                if (old != null)
                {
                    bool good;
                    try { good = valid(Utf8.GetString(old)); }
                    catch (DecoderFallbackException) { good = false; }
                    string copy = path + ".bak";
                    if (!good)
                    {
                        copy = path + ".broken";
                        if (File.Exists(copy)) copy += "." + Guid.NewGuid().ToString("N");
                    }
                    Stage(copy + ".part", old);
                    File.Move(copy + ".part", copy, good);
                }
            }
            File.Move(path + ".part", path, true);
            return true;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
    }
}
