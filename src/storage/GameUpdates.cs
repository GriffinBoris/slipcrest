#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using FileAccess = Godot.FileAccess;
using System.Globalization;
using Slipcrest.Storage;

namespace Slipcrest.Runtime;

public partial class GameUpdates : RefCounted
{
    // The managed Steam shortcut owns downloads and activation. Other exported
    // copies check the same public feed and can open the fixed releases page.
    public const int RESTART = 42;
    public const string RELEASES = "https://github.com/GriffinBoris/slipcrest/releases/latest";
    public const int RECHECK_MS = 15 * 60 * 1000;
    public static readonly GArray PENDING = new GArray { "available", "preparing", "downloading", "verifying", "ready" };
    public static readonly GDict HEADINGS = new GDict
    {
        ["checking"] = "CHECKING FOR UPDATES",
        ["current"] = "UP TO DATE",
        ["available"] = "UPDATE REQUIRED",
        ["preparing"] = "PREPARING DOWNLOAD",
        ["downloading"] = "DOWNLOADING",
        ["verifying"] = "TESTING THE BUILD",
        ["ready"] = "RESTART REQUIRED",
        ["starting"] = "STARTING UP",
        ["updated"] = "UPDATE COMPLETE",
        ["rollback"] = "UPDATE COULDN’T START",
        ["offline"] = "COULDN’T REACH GITHUB",
        ["failed"] = "UPDATE INTERRUPTED",
        ["space"] = "MORE SPACE NEEDED"
    };
    public static readonly GDict MESSAGES = new GDict
    {
        ["checking"] = "Checking the latest stable release before you ride.",
        ["current"] = "You have the latest release. You’re ready to ride.",
        ["available"] = "Download the update to keep playing. Your rides and controls will be kept.",
        ["preparing"] = "Checking free space for the new build.",
        ["downloading"] = "Keep Slipcrest open. Quitting discards this download.",
        ["verifying"] = "Checking the download and running a test ride. This may take a minute.",
        ["ready"] = "Save and restart to finish. Your tracks and controls will be kept.",
        ["starting"] = "Waiting for the new garage to open.",
        ["updated"] = "The new garage opened successfully. You’re ready to ride.",
        ["rollback"] = "The previous build is safe. Retry the update before riding.",
        ["offline"] = "Retry to play online, or play locally until your connection returns.",
        ["failed"] = "Check your connection and retry. Your installed game is unchanged.",
        ["space"] = "Free some storage on this device, then try again."
    };
    public static readonly GDict REASONS = new GDict
    {
        ["network"] = "Download interrupted. Check your connection and retry.",
        ["archive"] = "The update failed validation. Retry for a fresh copy.",
        ["storage"] = "Couldn’t write the update. Check free space and folder access.",
        ["probe"] = "The new build failed its test ride. Your installed game is safe."
    };
    public string folder = "";
    public HttpRequest web;
    public string current = ProjectSettings.GetSetting("application/config/version", "").AsString();
    public bool opened = false;
    public string phase = "checking";
    public string latest = "";
    public GArray notes = new GArray();
    public int total = 0;
    public double progress = 0.0;
    public double delay = 0.0;
    public bool sent_boot = false;
    public double guard = 0.0;
    public string error = "";
    public string last = "";
    public bool automatic = true;
    public int checked_at = -1;
    public double waiting = 0.0;
    public string @record = "";
    public string @required = "";
    private const string SaveError = "Couldn’t save update status. Check free space on this device.";
    private string _persisted = "";
    private double _retrySave;

    public bool enabled()
    {
        return !string.IsNullOrEmpty(folder) || web != null;
    }

    public bool locked()
    {
        if (!enabled())
        {
            return false;
        }
        return @required != "" || !(phase is "current" or "updated" or "offline");
    }

    public void connect_launcher(Node parent)
    {
        string path = OS.GetEnvironment("SLIPCREST_UPDATE_DIR");
        if (path.IsAbsolutePath() && DirAccess.DirExistsAbsolute(path))
        {
            folder = path;
        }
        else if (!OS.HasFeature("editor"))
        {
            web = new HttpRequest();
            web.BodySizeLimit = 16384;
            web.MaxRedirects = 5;
            web.Timeout = 12.0;
            parent.AddChild(web);
            web.Connect("request_completed", new Callable(this, nameof(_received)));
        }
        else
        {
            return;
        }
        begin("user://required-version");
        // The Steam launcher starts its own check, or is waiting for our boot receipt.
        if (web != null)
        {
            check();
        }
    }

    public void begin(string path)
    {
        @record = ProjectSettings.GlobalizePath(path);
        opened = true;
        guard = .35;
        @required = _persisted = "";
        SettingsFile.Read(@record, text =>
        {
            string saved = text.Trim();
            if (!valid_version(saved)) return false;
            _persisted = saved;
            if (newer(saved)) @required = saved;
            return true;
        }, out bool damaged);
        if (damaged) _persisted = "";
    }

    public static bool valid_version(Variant value)
    {
        if (!(value.VariantType == Variant.Type.String))
        {
            return false;
        }
        string[] parts = value.AsString().Split(".");
        if (parts.Length != 3)
        {
            return false;
        }
        foreach (string p in parts)
        {
            if (string.IsNullOrEmpty(p) || p.Length > 5 || !int.TryParse(p, NumberStyles.None, CultureInfo.InvariantCulture, out int number) || number.ToString(CultureInfo.InvariantCulture) != p)
            {
                return false;
            }
        }
        return true;
    }

    public bool newer(string candidate)
    {
        string[] a = candidate.Split(".");
        string[] b = current.Split(".");
        for (int i = 0; i < 3; i++)
        {
            if (StringExtensions.ToInt(a[i]) != StringExtensions.ToInt(b[i]))
            {
                return StringExtensions.ToInt(a[i]) > StringExtensions.ToInt(b[i]);
            }
        }
        return false;
    }

    public void _remember(string number)
    {
        @required = number;
        if (string.IsNullOrEmpty(@record)) return;
        if (error == SaveError) error = "";
        if (number == "")
        {
            DirAccess.RemoveAbsolute(@record + ".bak");
            DirAccess.RemoveAbsolute(@record);
            _persisted = "";
            return;
        }
        if (_persisted == number) return;
        if (SettingsFile.Write(@record, number, text => valid_version(text.Trim())))
            _persisted = number;
        else
        {
            _retrySave = 3;
            error = SaveError;
        }
    }

    public void _request(string cmd)
    {
        last = "";
        waiting = 0.0;
        delay = 0.0;
        if (!SettingsFile.Write(folder.PathJoin("command"), cmd))
        {
            error = "Launcher unavailable. Close and reopen Slipcrest.";
            phase = "failed";
        }
        else if (cmd == "check")
        {
            phase = "checking";
        }
        else if (cmd == "download")
        {
            phase = "preparing";
            progress = 0.0;
        }
    }

    public void check() => check(false);
    public void check(bool auto_close)
    {
        automatic = auto_close;
        opened = true;
        error = "";
        guard = .35;
        if (web != null)
        {
            phase = "checking";
            if (web.Request(RELEASES + "/download/update.json") != Error.Ok)
            {
                apply_status(new GDict { ["phase"] = "offline" });
            }
        }
        else
        {
            _request("check");
        }
    }

    public void _received(int result, int code, string[] _headers, byte[] bytes)
    {
        if ((HttpRequest.Result)result != HttpRequest.Result.Success || code != 200)
        {
            apply_status(new GDict { ["phase"] = "offline" });
            return;
        }
        Variant info = Json.ParseString(System.Text.Encoding.UTF8.GetString(bytes));
        if (!(info.VariantType == Variant.Type.Dictionary) || info.AsGodotDictionary().GetValueOrDefault("format").AsInt32() != 1 || !valid_version(info.AsGodotDictionary().GetValueOrDefault("version")))
        {
            apply_status(new GDict { ["phase"] = "failed" });
            return;
        }
        info.AsGodotDictionary()["phase"] = newer(info.AsGodotDictionary()["version"].AsString()) ? "available" : "current";
        apply_status(info);
    }

    public void apply_status(Variant status)
    {
        string old_phase = phase;
        phase = "failed";
        if (status.VariantType == Variant.Type.Dictionary && HEADINGS.ContainsKey(status.AsGodotDictionary().GetValueOrDefault("phase")))
        {
            phase = status.AsGodotDictionary()["phase"].AsString();
        }
        if (phase == "failed" && status.VariantType == Variant.Type.Dictionary && status.AsGodotDictionary().GetValueOrDefault("reason").VariantType == Variant.Type.String)
        {
            error = REASONS.GetValueOrDefault(status.AsGodotDictionary()["reason"], "").AsString();
        }
        if (PENDING.Contains(phase) || (phase == "rollback" && status.AsGodotDictionary().ContainsKey("version")))
        {
            Variant version = status.AsGodotDictionary().GetValueOrDefault("version", latest);
            Variant changes = status.AsGodotDictionary().GetValueOrDefault("notes", notes);
            Variant size = status.AsGodotDictionary().GetValueOrDefault("bytes", total);
            if (!valid_version(version) || !newer(version.AsString()) || !(changes.VariantType == Variant.Type.Array) || !(size.VariantType == Variant.Type.Float || size.VariantType == Variant.Type.Int))
            {
                phase = "failed";
            }
            else
            {
                latest = version.AsString();
                notes = changes.AsGodotArray();
                total = size.AsInt32();
                _remember(latest);
            }
        }
        if (phase is "current" or "updated")
        {
            _remember("");
            checked_at = (int)(long)Time.GetTicksMsec();
            if (phase == "current" && automatic)
            {
                opened = false;
            }
        }
        else if (phase == "offline")
        {
            checked_at = (int)(long)Time.GetTicksMsec();
        }
        if (phase != "checking")
        {
            automatic = false;
        }
        if (locked() || (phase is "updated" or "offline"))
        {
            opened = true;
        }
        if (old_phase != phase)
        {
            guard = opened ? .35 : 0.0;
        }
        waiting = 0.0;
    }

    public bool online_check_due()
    {
        return enabled() && (phase == "offline" || checked_at == -1 || (long)Time.GetTicksMsec() - checked_at >= RECHECK_MS);
    }

    public void poll(double dt, bool garage)
    {
        if (!enabled())
        {
            return;
        }
        if (@record != "" && @required != "" && _persisted != @required && (_retrySave -= dt) <= 0)
            _remember(@required);
        guard = Math.Max(0.0, guard - dt);
        if (garage && !opened && checked_at != -1 && (long)Time.GetTicksMsec() - checked_at >= RECHECK_MS)
        {
            check(true);
        }
        if (web != null)
        {
            return;
        }
        if (!sent_boot && Engine.GetFramesDrawn() >= 2)
        {
            sent_boot = SettingsFile.Write(folder.PathJoin("booted"), current);
        }
        if (phase is "checking" or "starting" or "preparing" or "downloading" or "verifying")
        {
            waiting += dt;
            double limit = new GDict { ["starting"] = 105.0, ["downloading"] = 930.0, ["verifying"] = 180.0 }.GetValueOrDefault(phase, 24.0).AsDouble();
            if (waiting > limit)
            {
                apply_status(new GDict { ["phase"] = "failed" });
                error = "Launcher didn’t respond. Try again or reopen Slipcrest.";
            }
        }
        delay -= dt;
        if (delay > 0.0 || FileAccess.FileExists(folder.PathJoin("command")))
        {
            return;
        }
        delay = .12;
        using var file = FileAccess.Open(folder.PathJoin("state.json"), FileAccess.ModeFlags.Read);
        if (file == null || file.GetLength() > 16384)
        {
            return;
        }
        string data = file.GetAsText();
        if (data != last)
        {
            last = data;
            apply_status(Json.ParseString(data));
        }
        if (phase == "downloading" && total > 0)
        {
            using var archive = FileAccess.Open(folder.PathJoin("archive"), FileAccess.ModeFlags.Read);
            if (archive != null)
            {
                progress = Math.Clamp((double)archive.GetLength() / total, 0.0, 1.0);
            }
        }
    }

    public string badge()
    {
        if (phase == "available")
        {
            return "Required   " + latest;
        }
        else if (phase == "ready")
        {
            return "Restart";
        }
        else if (phase == "checking")
        {
            return "Checking…";
        }
        else if (phase == "offline")
        {
            return "Offline";
        }
        else if (phase == "failed" || phase == "space" || phase == "rollback")
        {
            return "Retry";
        }
        return "v" + current;
    }

    public void show()
    {
        opened = true;
        automatic = false;
        error = "";
    }

    public string press(string cmd)
    {
        if (guard > 0.0)
        {
            return "";
        }
        if (cmd is "back" or "pause")
        {
            if (locked())
            {
                return cmd == "back" ? "quit" : "";
            }
            opened = false;
            return "";
        }
        if (cmd != "ok")
        {
            return "";
        }
        error = "";
        if (phase == "available")
        {
            if (web != null)
            {
                if (OS.ShellOpen(RELEASES) != Error.Ok)
                {
                    error = "Open github.com/GriffinBoris/slipcrest/releases/latest to update.";
                }
            }
            else
            {
                _request("download");
            }
        }
        else if (phase == "ready")
        {
            return "restart";
        }
        else if (phase == "updated")
        {
            opened = false;
        }
        else if (phase == "current" || phase == "failed" || phase == "offline" || phase == "space" || phase == "rollback")
        {
            check();
        }
        return "";
    }

    public void draw(Node2D ui, Vector2 size)
    {
        double x = (size.X - 1016.0) * .5;
        double y = (size.Y - 586.0) * .5;
        double left = x + 62.0;
        ui.Call("box", 0, 0, size.X, size.Y, new Color("040b13b8"));
        ui.Call("box", x, y, 1016, 586, new Color("101a24fa"));
        ui.Call("box", x, y, 1016, 5, ui.Get("ORANGE").AsColor());
        ui.Call("mark", left, y + 42, .82);
        ui.Call("txt", new Vector2((float)(left + 68), (float)(y + 61)), "SLIPCREST    /    GAME UPDATES", 22, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
        ui.Call("txt", new Vector2((float)(x + 954), (float)(y + 61)), "INSTALLED     " + current, 21, ui.Get("DIM").AsColor(), ui.Get("body").As<Font>(), 2);
        ui.Call("txt", new Vector2((float)(left - 4), (float)(y + 146)), HEADINGS[phase].AsString(), 65, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
        bool pending = PENDING.Contains(phase);
        if (pending)
        {
            string line = "VERSION   " + latest + string.Format(CultureInfo.InvariantCulture, "      /      {0} MB", (int)Math.Ceiling((double)(total / 1000000.0)));
            if (web != null)
            {
                line = "VERSION   " + latest;
            }
            else if (phase == "downloading")
            {
                line += string.Format(CultureInfo.InvariantCulture, "      /      {0}%", (int)Math.Floor((double)(progress * 100.0)));
            }
            ui.Call("txt", new Vector2((float)left, (float)(y + 199)), line, 25, ui.Get("CYAN").AsColor(), ui.Get("DISPLAY").As<Font>());
            ui.Call("box", left, y + 223, 892, 5, new Color("394957"));
            if (phase is "downloading" or "verifying" or "ready")
            {
                ui.Call("box", left, y + 223, 892 * (phase == "downloading" ? progress : 1.0), 5, ui.Get("CYAN").AsColor());
            }
            for (int i = 0; i < Math.Min(notes.Count, 3); i++)
            {
                string note = notes[i].AsString();
                double width = ui.Get("body").As<Font>().GetStringSize(note, HorizontalAlignment.Left, -1, 25).X;
                int px = Math.Min(25, (int)Math.Floor((double)(25.0 * 858.0 / Math.Max(1.0, width))));
                ui.Call("slash", left, y + 267 + 43 * i, 13, 10, ui.Get("ORANGE").AsColor(), 4.0);
                ui.Call("txt", new Vector2((float)(left + 27), (float)(y + 280 + 43 * i)), note, px);
            }
        }
        else
        {
            ui.Call("box", left, y + 206, 892, 1, new Color("394957"));
            string title = !string.IsNullOrEmpty(@required) ? "REQUIRED     /     " + @required : "SLIPCREST     /     STABLE RELEASES";
            ui.Call("txt", new Vector2((float)left, (float)(y + 282)), title, 31, ui.Get("CYAN").AsColor(), ui.Get("DISPLAY").As<Font>());
            string detail = locked() ? "Install the latest release to play." : "Your saved rides stay on this device.";
            ui.Call("txt", new Vector2((float)left, (float)(y + 335)), detail, 24, ui.Get("DIM").AsColor());
        }
        string message = !string.IsNullOrEmpty(error) ? error : MESSAGES[phase].AsString();
        if (string.IsNullOrEmpty(error))
        {
            if (phase == "offline" && !string.IsNullOrEmpty(@required))
            {
                message = "Reconnect and retry to install the required update.";
            }
            else if (phase == "available" && web != null)
            {
                message = "Download the latest release, then quit and replace your copy.";
            }
        }
        ui.Call("txt", new Vector2((float)left, (float)(y + 434)), message, 22, !string.IsNullOrEmpty(error) ? ui.Get("YELLOW").AsColor() : ui.Get("DIM").AsColor());
        string action = new GDict
        {
            ["available"] = "DOWNLOAD",
            ["ready"] = "RESTART & PLAY",
            ["current"] = "CHECK AGAIN",
            ["failed"] = "TRY AGAIN",
            ["space"] = "TRY AGAIN",
            ["offline"] = "TRY AGAIN",
            ["updated"] = "CONTINUE",
            ["rollback"] = "CHECK AGAIN"
        }.GetValueOrDefault(phase, "").AsString();
        if (web != null && phase == "available")
        {
            action = "OPEN RELEASE";
        }
        string back = phase == "offline" ? "LOCAL PLAY" : "BACK";
        if (locked())
        {
            back = web != null ? "QUIT" : "EXIT TO STEAM";
        }
        if (!string.IsNullOrEmpty(action))
        {
            ui.Call("slash", left - 5, y + 480, 376, 63, ui.Get("ORANGE").AsColor());
            ui.Call("txt", new Vector2((float)(left + 183), (float)(y + 522)), "A / ENTER     " + action, 28, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>(), 1);
        }
        ui.Call("txt", new Vector2((float)(left + (!string.IsNullOrEmpty(action) ? 413.0 : 0.0)), (float)(y + 522)), "B / ESC     " + back, 27, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
    }
}
