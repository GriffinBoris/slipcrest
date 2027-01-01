#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using System.Globalization;
using Slipcrest.Input;

namespace Slipcrest.Runtime;

public partial class RidePreferences : RefCounted
{
    // Device-local choices. Neither the room creator nor a downloaded world
    // changes the player's input curve, audio mix or rendering budget.
    public static readonly GArray LABELS = new GArray
    {
        "Steering",
        "Throttle",
        "Air response",
        "Countersteer",
        "Frame target",
        "Telemetry",
        "HUD",
        "Master volume",
        "Ride name",
        "Mirrors",
        "Shadows",
        "Terrain",
        "Vegetation",
        "Particles",
        "Anti-aliasing",
        "Back"
    };
    public static readonly GArray NAMES = new GArray
    {
        "Scout",
        "Sierra",
        "Raven",
        "Strider",
        "Flint",
        "Arrow",
        "Atlas",
        "Comet",
        "Echo",
        "Tango",
        "Nova",
        "Duster",
        "Mesa",
        "Bandit",
        "Luna",
        "Delta"
    };
    public static readonly GArray LEVELS = new GArray
    {
        new GArray { "Precise", "Linear", "Quick", "Sharp" },
        new GArray { "Progressive", "Linear", "Quick", "Instant" },
        new GArray { "Smooth", "Standard", "Fast" },
        new GArray { "Manual", "Light", "Strong" },
        new GArray { "Native", "60 FPS", "45 FPS", "30 FPS", "Performance" },
        new GArray { "Off", "On" },
        new GArray { "Full", "Minimal", "Contrast" },
        new GArray { "Mute", "10%", "20%", "30%", "40%", "50%", "60%", "70%", "80%", "90%", "100%" },
        NAMES,
        new GArray { "Off", "On" },
        new GArray { "Auto", "Short", "Full", "Off" },
        new GArray { "Auto", "Light", "Full" },
        new GArray { "Auto", "Near", "Full" },
        new GArray { "Auto", "Light", "Full" },
        new GArray { "Auto", "FXAA", "MSAA 2x", "Off" }
    };
    public static readonly GArray TIPS = new GArray
    {
        "Adjust the steering curve. Full stick still reaches full lock.",
        "Shape trigger response. Instant delivers full power sooner.",
        "Scale pitch, roll and yaw authority during a jump.",
        "Help catch a slide as you release the steering stick.",
        "Native locks resolution. Performance cuts 3D load and keeps text sharp.",
        "Show FPS, frame time, render scale and the incoming sand queue.",
        "Select the full dash, a small speed readout or high contrast.",
        "The volume of all game sounds on this device.",
        "Share a callsign with your room. Your number identifies your seat.",
        "Cockpit mirror in a rail, truck or UTV. Single screen only.",
        "Short keeps nearby shadows. Off keeps the baked dune shading.",
        "Light draws fewer triangles. Tire contact stays at full detail.",
        "Near limits distant grass and scrub while keeping landmarks.",
        "Light reduces visible grit. Displaced sand stays in the simulation.",
        "FXAA smooths edges. MSAA 2x keeps fine silhouettes sharp."
    };
    public GArray values = new GArray { 1, 1, 1, 0, 1, 0, 0, 10, 0, 0, 0, 0, 0, 0, 0 };
    public bool open = false;
    public int previous = 0;
    public const double BALANCED = .85;
    public const double SPLIT_FLOOR = .80;
    public const double FULL = 1.0;
    // When a frame takes too long, pixels go first, a twentieth of them at a time. Only then
    // the picture loses a part, one after the other: the far shadows, the bounced light with the
    // smooth edges, the finest spray, the finest ground. All of it comes back in reverse.
    public const int CUTS = 4;
    public int cuts = 0;
    private double _patience = 8, _sinceRaise = 1000;
    public const int PERFORMANCE = 4;
    public bool fallback = false;
    public int stalled = 0;
    public long last_frame_us = 0;
    public double scale = 1.0;
    public double period = 0.0;
    public int frames = 0;
    public double smooth = 16.66;
    public int slow = 0;
    public int fast = 0;
    public double recovery_delay = 0.0;
    public double physics_us = 0.0;
    public const int SHADOWS = 10;
    public const int TERRAIN = 11;
    public const int VEGETATION = 12;
    public const int PARTICLES = 13;
    public const int AA = 14;
    public string device = "";
    public double baseline_ms = 0.0;
    public bool measuring = false;
    public int warmup = 0;
    private readonly float[] _samples = new float[48], _tail = new float[360];
    private int _sampleCount;
    public int FrameCount { get; private set; }
    internal bool Adaptive => values[4].AsInt32() is > 0 and < PERFORMANCE;
    public double slow_ms = 0.0;
    public int spikes = 0;
    public double history_time = 0.0;
    public bool light_spray = false;
    public bool calibrated_light = false;

    // The live garage doubles as a short hardware probe. Ignore initial pipeline
    // compilation and any time spent unfocused. Keep explicit settings intact.
    public void prepare(RideGame g)
    {
        if (g.demo || DisplayServer.GetName() == "headless")
        {
            return;
        }
        device = string.Format(CultureInfo.InvariantCulture, "{0} / {1} / {2}", RenderingServer.GetVideoAdapterName(), RenderingServer.GetCurrentRenderingDriverName(), g.GetWindow().Size);
        if (g.config.GetValue("render_test", "device", "").AsString() == device)
        {
            baseline_ms = g.config.GetValue("render_test", "ms", 0.0).AsDouble();
        }
        _sampleCount = warmup = 0;
        measuring = baseline_ms <= 0.0 && Adaptive;
        calibrated_light = baseline_ms > 37.0;
        if (Adaptive)
        {
            bool heavy = measuring || baseline_ms > 18.0;
            scale = heavy ? BALANCED : FULL;
            cuts = heavy ? CUTS : 0;
            fallback = calibrated_light;
        }
    }

    public void observe(RideGame g, double dt)
    {
        double ms = dt * 1000.0;
        _tail[FrameCount++] = (float)ms;
        history_time += dt;
        if (history_time >= 3.0 || FrameCount == _tail.Length)
        {
            var window = _tail.AsSpan(0, FrameCount);
            window.Sort();
            slow_ms = window[(int)(.99 * FrameCount)];
            double threshold = Math.Max(33.34, window[FrameCount / 2] * 1.75);
            spikes = 0;
            foreach (float duration in window)
                if (duration > threshold) spikes++;
            FrameCount = 0;
            history_time = 0.0;
        }
        if (!measuring || g.mode != RideGame.Mode.GARAGE || g.updates.opened)
        {
            return;
        }
        // Six consecutive slow presents trigger fallback in tick(). Measure
        // before that switch, never save a cheaper frame as the original cost.
        warmup += 1;
        if (warmup > 10 && !fallback)
        {
            _samples[_sampleCount++] = (float)ms;
        }
        if (dt > .060 && stalled >= 5 && !fallback)
        {
            baseline_ms = ms;
        }
        else if (_sampleCount == _samples.Length && !fallback)
        {
            Array.Sort(_samples);
            baseline_ms = _samples[_samples.Length / 2];
        }
        else
        {
            return;
        }
        measuring = false;
        calibrated_light = baseline_ms > 37.0;
        if (calibrated_light)
        {
            fallback = true;
            apply_scale(g);
        }
        else if (baseline_ms <= 17.1)
        {
            scale = FULL;
            cuts = 0;
        }
        g.config.SetValue("render_test", "device", device);
        g.config.SetValue("render_test", "ms", baseline_ms);
        g.save_stats();
        GD.Print("Garage benchmark ", device, "  ", Mathf.Snapped(baseline_ms, .1), " ms");
    }

    public void read(ConfigFile cfg)
    {
        for (int i = 0; i < values.Count; i++)
        {
            Variant v = cfg.GetValue("preferences", LABELS[i].AsString(), values[i].AsInt32());
            if (v.VariantType == Variant.Type.Int)
            {
                values[i] = Math.Clamp(v.AsInt32(), 0, LEVELS[i].AsGodotArray().Count - 1);
            }
        }
        mix();
    }

    public void store(ConfigFile cfg)
    {
        for (int i = 0; i < values.Count; i++)
        {
            cfg.SetValue("preferences", LABELS[i].AsString(), values[i].AsInt32());
        }
    }

    public void mix()
    {
        AudioServer.SetBusVolumeDb(0, (float)Mathf.LinearToDb(Math.Max(.00001, values[7].AsInt32() * .1)));
        AudioServer.SetBusMute(0, values[7].AsInt32() == 0);
    }

    public void press(RideGame g, string cmd)
    {
        if (cmd is "up" or "down")
        {
            g.cursor = Mathf.PosMod(g.cursor + (cmd == "down" ? 1 : -1), LABELS.Count);
        }
        else if ((cmd is "back" or "pause") || (cmd == "ok" && g.cursor == values.Count))
        {
            open = false;
            g.cursor = previous;
            g.save_stats();
        }
        else if ((cmd is "ok" or "left" or "right") && g.cursor < values.Count)
        {
            int k = g.cursor;
            values[k] = Mathf.PosMod(values[k].AsInt32() + (cmd == "left" ? -1 : 1), LEVELS[k].AsGodotArray().Count);
            if (k >= SHADOWS || k == 4)
            {
                measuring = false;
            }
            if (k >= SHADOWS)
            {
                apply_scale(g);
            }
            if (k == 4)
            {
                scale = FULL;
                cuts = 0;
                fallback = false;
                stalled = 0;
                frames = 0;
                period = 0.0;
                fast = 0;
                slow = 0;
                recovery_delay = 0.0;
                apply_scale(g);
            }
            if (k == 7)
            {
                mix();
            }
        }
    }

    public GArray control(GArray input, Machine m)
    {
        if (values[0].AsInt32() == 1 && values[1].AsInt32() == 1 && values[2].AsInt32() == 1 && values[3].AsInt32() == 0)
        {
            return input;
        }
        return DriverInput.Shape(input, m.physics, values[0].AsInt32(), values[1].AsInt32(), values[2].AsInt32(), values[3].AsInt32());
    }

    private static bool? _shortShadows;
    internal bool RideShortShadows;

    public void apply_scale(RideGame g) => ApplyScale(g);

    /// <summary>Puts the chosen budget into the picture. A preview shows it bare or whole for
    /// once. Whatever changes during a ride does so slowly.</summary>
    internal void ApplyScale(RideGame g, bool? bare = null, bool slowly = false)
    {
        bool light = fallback || values[4].AsInt32() == PERFORMANCE;
        if (light)
        {
            // Keep the 2D canvas native. Limit the 3D cost on large TVs as well.
            scale = Math.Clamp(810.0 / Math.Max(1.0, g.GetWindow().Size.Y), .5, .70);
        }
        else
        {
            scale = Math.Max(scale, g.active == 2 ? SPLIT_FLOOR : BALANCED);
        }
        // Limit the orbit scene independently. Panel pixels and vehicle meshes
        // stay unchanged. The ride restores its own budget when launched.
        bool orbit = Adaptive && g.mode is RideGame.Mode.GARAGE or RideGame.Mode.SHOP or RideGame.Mode.JOIN;
        double draw_scale = bare switch { true => BALANCED, false => FULL, _ => orbit ? Math.Min(scale, BALANCED) : scale };
        int cut = !g.high || (bare ?? (light || orbit)) ? CUTS : bare == false ? 0 : cuts;
        int shadows = values[SHADOWS].AsInt32(), terrain = values[TERRAIN].AsInt32(), plants = values[VEGETATION].AsInt32(), grit = values[PARTICLES].AsInt32();
        bool far = shadows == 2 || (shadows == 0 && cut < 1);
        bool lean = terrain == 1 || (terrain == 0 && cut >= 4);
        bool near = plants == 1 || (plants == 0 && (light || !g.high));
        bool clear = terrain == 2 || (terrain == 0 && g.high && !light);
        light_spray = grit == 1 || (grit == 0 && cut >= 3);
        foreach (Variant viewValue in g.views)
        {
            SubViewport view = viewValue.As<SubViewport>();
            view.Scaling3DMode = draw_scale < 1.0 ? Viewport.Scaling3DModeEnum.Fsr : Viewport.Scaling3DModeEnum.Bilinear;
            view.FsrSharpness = 1.35f;
            view.Scaling3DScale = (float)draw_scale;
            view.MeshLodThreshold = (float)((g.high ? 1.0 : 1.65) / (view.Scaling3DScale * view.Scaling3DScale));
        }
        foreach (Variant fieldValue in g.fields)
        {
            GroundMesh field = fieldValue.As<GroundMesh>();
            field.Detail(lean, slowly);
            field.material.SetShaderParameter("economy", terrain == 1 || (light && terrain == 0));
            field.material.SetShaderParameter("pixel_filter", 1 + .18 * Math.Min(1, (1 - draw_scale) / .15));
            field.plants.reduced = near;
        }
        // The wet field is shared. Light terrain avoids the extra scene
        // color copy per view while retaining wheel waves and sediment.
        g.WaterOptics(clear);
        g.desert.budget = draw_scale;
        g.desert.Quality(cut < 2, far, g.high && !light, slowly);
        SmoothEdges(g);
        g.desert.key.ShadowEnabled = shadows != 3;
        // Replacing the global shadow filter invalidates compiled pipelines.
        // Keep the ride's starting filter as resolution and split count adapt.
        bool shortFilter = Adaptive && shadows == 0 && !orbit ? !g.high || RideShortShadows : !far;
        if (_shortShadows != shortFilter)
        {
            RenderingServer.DirectionalSoftShadowFilterSetQuality(shortFilter ? RenderingServer.ShadowQuality.SoftLow : RenderingServer.ShadowQuality.SoftHigh);
            RenderingServer.DirectionalShadowAtlasSetSize(shortFilter ? 2048 : 4096, true);
            _shortShadows = shortFilter;
        }
        if (bare == null && g.views.Count > 0)
            Report(g, draw_scale, [cut < 2, !lean, !light_spray, far, cut < 2, g.high && !light, !near, clear]);
    }

    // Bounced light and multisampling come and go together. Each pair of settings is a layout of
    // its own on the graphics card, and only two of them are warmed up before the first ride.
    private void SmoothEdges(RideGame g)
    {
        int aa = values[AA].AsInt32();
        bool multi = aa == 2 || (aa == 0 && g.desert.Bounced);
        foreach (Variant viewValue in g.views)
        {
            SubViewport view = viewValue.As<SubViewport>();
            view.ScreenSpaceAA = aa == 1 || (aa == 0 && !multi) ? Viewport.ScreenSpaceAAEnum.Fxaa : Viewport.ScreenSpaceAAEnum.Disabled;
            view.Msaa3D = multi ? Viewport.Msaa.Msaa2X : Viewport.Msaa.Disabled;
        }
    }

    // What a player may see change when the budget moves. One line in the log for every change,
    // written at once, so that a ride on another machine can be read afterwards.
    private static readonly string[] Parts = ["edge smoothing", "fine ground", "full spray", "long shadows", "bounced light", "glow", "far plants", "clear water"];
    private readonly bool[] _shown = new bool[Parts.Length];
    private double _drawn;
    public string LastChange { get; private set; } = "";

    private void Report(RideGame g, double drawn, ReadOnlySpan<bool> shown)
    {
        var lost = new List<string>();
        var back = new List<string>();
        for (int i = 0; i < Parts.Length; i++)
            if (shown[i] != _shown[i]) (shown[i] ? back : lost).Add(Parts[i]);
        if (lost.Count + back.Count > 0 || Math.Abs(drawn - _drawn) > .001)
        {
            var text = new System.Text.StringBuilder();
            text.Append(CultureInfo.InvariantCulture, $"Quality: 3D at {100 * drawn:0}%, was {100 * _drawn:0}%");
            if (lost.Count > 0) text.Append(", without ").AppendJoin(", ", lost);
            if (back.Count > 0) text.Append(", with ").AppendJoin(", ", back);
            text.Append(CultureInfo.InvariantCulture, $". {smooth:0.0} ms a frame, worst {slow_ms:0.0}");
            if (g.mode == RideGame.Mode.RIDE && g.Riders.Count > 0)
                text.Append(CultureInfo.InvariantCulture, $", {g.atlas.location(g, 0)} at {g.Riders[0].p.X:0}, {g.Riders[0].p.Z:0}");
            LastChange = text.ToString();
            GD.Print(LastChange);
        }
        _drawn = drawn;
        shown.CopyTo(_shown);
    }

    // Physics catch-up can cap delta on a very slow GPU. Measure actual time
    // between presented frames, ignoring a focus change or a long load.
    public void present(RideGame g)
    {
        long now = (long)Time.GetTicksUsec();
        double dt = (now - last_frame_us) * .000001;
        last_frame_us = now;
        if (dt > 1.0 || !g.GetWindow().HasFocus())
        {
            stalled = 0;
            return;
        }
        if (dt > 0.0)
        {
            observe(g, dt);
        }
        tick(g, dt);
    }

    public void tick(RideGame g, double dt)
    {
        if (dt <= 0.0 || g.views.Count == 0)
        {
            return;
        }
        bool bounced = g.desert.Bounced;
        g.desert.Ease(dt);
        if (g.desert.Bounced != bounced) SmoothEdges(g);
        foreach (Variant field in g.fields) field.As<GroundMesh>().Ease(dt);
        bool adaptive = Adaptive && !g.demo;
        if (adaptive && !fallback)
        {
            // One expensive shader compilation should never force this tier.
            stalled = dt > .060 ? stalled + 1 : 0;
            if (stalled >= 6)
            {
                fallback = true;
                fast = 0;
                slow = 0;
                stalled = 0;
                apply_scale(g);
            }
        }
        frames += 1;
        period += dt;
        if (period < .8)
        {
            return;
        }
        smooth = 1000.0 * period / frames;
        double elapsed = period;
        period = 0.0;
        frames = 0;
        if (!adaptive)
        {
            return;
        }
        if (fallback)
        {
            // Recover only with sustained headroom. Return through Balanced
            // so the next frame does not have to rebuild all effects at once.
            fast = smooth < 20.0 ? fast + 1 : 0;
            if (fast >= 10 && (!calibrated_light || smooth < 14.0))
            {
                fallback = false;
                fast = 0;
                scale = BALANCED;
                cuts = CUTS;
                recovery_delay = _patience;
                apply_scale(g);
            }
            return;
        }
        if (measuring && g.mode == RideGame.Mode.GARAGE)
        {
            return;
        }
        recovery_delay = Math.Max(0.0, recovery_delay - elapsed);
        _sinceRaise += elapsed;
        double target = 1000.0 / (values[4].AsInt32() switch { 2 => 45, 3 => 30, _ => 60 });
        slow = smooth > target * 1.10 ? slow + 1 : 0;
        fast = smooth <= target * 1.025 ? fast + 1 : 0;
        if (slow >= 3 && smooth > Math.Max(35.0, target * 1.60) && cuts == CUTS && baseline_ms > 0.0)
        {
            fallback = true;
            fast = 0;
            slow = 0;
            apply_scale(g);
            return;
        }
        if (slow >= 2 && Lower(g.active == 2))
        {
            // Far too slow is worth a step every time it is measured.
            slow = smooth > target * 1.3 ? 1 : 0;
            // What did not fit a moment ago is not tried again soon, or it would come and go.
            _patience = _sinceRaise < 12 ? Math.Min(120, 2 * _patience) : _sinceRaise > 90 ? 8 : _patience;
            recovery_delay = _patience;
        }
        else if (fast >= 4 && (recovery_delay <= 0 || smooth <= target * .80) && Raise())
        {
            fast = 0;
            _sinceRaise = 0;
        }
        else return;
        ApplyScale(g, slowly: true);
    }

    private bool Lower(bool split)
    {
        if (scale > BALANCED + .001) scale = Math.Max(BALANCED, scale - .05);
        else if (cuts < CUTS) cuts++;
        else if (split && scale > SPLIT_FLOOR) scale = SPLIT_FLOOR;
        else return false;
        return true;
    }

    private bool Raise()
    {
        if (scale < BALANCED - .001) scale = BALANCED;
        else if (cuts > 0) cuts--;
        else if (scale < FULL) scale = Math.Min(FULL, scale + .05);
        else return false;
        return true;
    }

    public GArray tabs(RideGame g, GArray rows)
    {
        if (open)
        {
            return new GArray { new GArray { "HANDLING", "DISPLAY", "PROFILE", "DETAIL" }, new GArray { 0, 4, 8, 10 } };
        }
        if (g.mode == RideGame.Mode.SHOP)
        {
            if (g.pit.lab || g.pit.log_open)
            {
                return new GArray { new GArray { "WORKSHOP" }, new GArray { 0 } };
            }
            return new GArray { new GArray { "PARTS", "STYLE", "GARAGE" }, new GArray { 0, rows.IndexOf("Gearbox"), rows.IndexOf("Build slot") } };
        }
        if (g.mode == RideGame.Mode.PAUSE)
        {
            var titles = new GArray();
            var stops = new GArray();
            int first = 0;
            foreach (var page in RideMenu.paused(g))
            {
                titles.Add(page.Title);
                stops.Add(first);
                first += page.Rows.Count;
            }
            return new GArray { titles, stops };
        }
        return new GArray { new GArray { "GARAGE" }, new GArray { 0 } };
    }

    public void tab(RideGame g, string cmd)
    {
        GArray list = g.rows();
        GArray stops = tabs(g, list)[1].AsGodotArray();
        int page = stops.TakeWhile(stop => stop.AsInt32() <= g.cursor).Count() - 1;
        g.cursor = stops[Mathf.PosMod(page + (cmd == "next_tab" ? 1 : -1), stops.Count)].AsInt32();
    }

    /// <summary>The first row of the open page and the row after its last.</summary>
    internal Vector2I Bounds(RideGame g, GArray list) => Bounds(g, list, out _, out _);

    private Vector2I Bounds(RideGame g, GArray list, out GArray titles, out int page)
    {
        GArray data = tabs(g, list);
        GArray stops = data[1].AsGodotArray();
        titles = data[0].AsGodotArray();
        page = stops.TakeWhile(stop => stop.AsInt32() <= g.cursor).Count() - 1;
        return new Vector2I(stops[page].AsInt32(), page + 1 < stops.Count ? stops[page + 1].AsInt32() : list.Count);
    }

    public Vector2I draw_tabs(Node2D ui, GArray list, double y)
    {
        var bounds = Bounds(ui.Get("game").As<RideGame>(), list, out var titles, out int page);
        ui.Call("menu_tabs", titles, page, y);
        return bounds;
    }

    public void diagnostic(Node2D ui, Vector2 size)
    {
        if (values[5].AsInt32() != 0)
        {
            RideGame g = ui.Get("game").As<RideGame>();
            int queue = g.session is RoomRide ? ((RoomSand)g.sand).backlog : 0;
            string report = string.Format(CultureInfo.InvariantCulture, "{0} FPS   {1:F1} MS   P99 {2:F1}   PHYS {3:F1}   {4}%   SOIL {5}", (int)Math.Round((double)(1000.0 / smooth), MidpointRounding.AwayFromZero), smooth, slow_ms, physics_us * .001, (int)Math.Round((double)(scale * 100.0), MidpointRounding.AwayFromZero), queue);
            double top = size.Y - 48.0;
            if (g.active == 2)
            {
                // Centre the shared readout on the divider, clear of both riders.
                top = g.layout == 1 ? size.Y - 303.0 : size.Y * .5 - 19.0;
            }
            ui.Call("box", size.X * .5 - 284.0, top, 568.0, 38.0, new Color("07111cea"));
            ui.Call("txt", new Vector2((float)(size.X * .5), (float)(top + 26.0)), report, 18, ui.Get("CYAN").AsColor(), ui.Get("DISPLAY").As<Font>(), 1);
        }
    }
}
