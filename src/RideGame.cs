#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using System.Globalization;
using Slipcrest.Camera;
using Slipcrest.Gameplay;
using Slipcrest.Input;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Rendering.Effects;

namespace Slipcrest.Runtime;

public partial class RideGame : Node
{
    public static class Mode
    {
        public const int GARAGE = 0;
        public const int JOIN = 1;
        public const int RIDE = 2;
        public const int PAUSE = 3;
        public const int HELP = 4;
        public const int SHOP = 5;
        public const int REPLAY = 6;
        public const int WALK = 7;
        public const int FRIEND = 8;
    }
    public static readonly GArray LAYOUTS = new GArray { "Solo", "Side by side", "Top & bottom" };
    public static readonly GArray WEATHER = new GArray { "Day", "Sunset", "Night", "Sandstorm", "Dusk ride", "Day cycle" };
    public static readonly GArray TRIM = new GArray { "Gearbox", "Paint", "Wheels", "Exhaust" };
    public static readonly GArray FINISHES = new GArray
    {
        new GArray { "Automatic", "Manual" },
        new GArray { "Stock", "Ember", "Glacier", "Volt", "Graphite" },
        new GArray { "Stock", "Black", "Bronze", "White" },
        new GArray { "Stock", "Sport", "Deep" }
    };
    public const int MARKED = 7;
    public static readonly GArray RIDES = new GArray { "MX 450", "ATV 700", "Sand Rail 1600", "Dune Twin 350", "Turbo UTV", "Trophy Truck" };
    public static readonly GArray DESCRIPTIONS = new GArray { "MOTOCROSS", "UTILITY QUAD", "SAND RAIL", "SPORT QUAD", "TURBO SIDE-BY-SIDE", "DESERT TRUCK" };
    public static readonly GArray PARTS = new GArray { "Tires", "Motor", "Power", "Suspension", "Pressure" };
    public static readonly GArray CHOICES = new GArray
    {
        new GArray { "All terrain", "Paddle", "Hardpack" },
        new GArray { "Stock", "Torque", "High rev", "Big bore", "Race build" },
        new GArray { "Standard", "Mellow", "Race", "Holeshot", "Unlimited" },
        new GArray { "Standard", "Plush", "Firm" },
        new GArray { "Standard", "Low", "High" }
    };
    public static readonly GArray NOTES = new GArray
    {
        new GArray { "A balanced tire for mixed terrain.", "Deep scoops bite into soft sand.", "Faster rolling on firm ground." },
        new GArray
        {
            "Factory gearing and power band.",
            "Pull harder at low speed.",
            "Trade low-end pull for top speed.",
            "More low-end torque for deep sand and steep climbs.",
            "A lighter flywheel and more power at high RPM."
        },
        new GArray
        {
            "A smooth, linear throttle.",
            "Ease into the power on loose slopes.",
            "More power and longer gears for fast runs.",
            "Quickest throttle response and short launch gears.",
            "Maximum power for long straights. Expect wheelspin."
        },
        new GArray { "Balanced for jumps and turns.", "More travel for rough crossings.", "Less body movement under load." },
        new GArray
        {
            "Balanced footprint for mixed sand.",
            "A wider footprint helps you float over deep sand.",
            "A smaller contact patch digs deeper into loose sand."
        }
    };
    public static readonly GArray CAMS = new GArray { "Chase", "Wide", "Helmet" };
    public FriendLobby lobby = new FriendLobby();
    public FriendRide session = new FriendRide();
    public string room_endpoint = RoomLink.ENDPOINT;
    public const double HALF_WIDTH = 4096.0;
    public Vector2 area_center = Vector2.Zero;
    public bool compact;
    public int mode;
    public int from_mode;
    public int layout = 0;
    public GArray selection = new GArray { 0, 1 };
    public GArray swap_choices = new GArray { 0, 1 };
    public GArray builds = new GArray { new GArray(), new GArray() };
    public int mechanic = 0;
    public GArray trims = new GArray { new GArray(), new GArray() };
    public int activity = RideEvents.FREE;
    public RideEvents @event = new RideEvents();
    public int weather = 0;
    public RideReplay replay = new RideReplay();
    public GarageBay bay = new GarageBay();
    public Workshop pit = new Workshop();
    public int menu_pad = RideControls.LEFT;
    public int trophies = 0;
    public GArray rescue_times = new GArray { 0.0, 0.0, 0.0 };
    public string event_profile = "";
    public int rescue_length = 0;
    public int lookout = -1;
    public GArray falls = new GArray { default(Variant), default(Variant) };
    public int site = 0;
    public int cursor = 0;
    public Sand sand = new Sand();
    public Sand free_world;
    public TrailStore trails;
    public GArray saved_marks = new GArray();
    public Tow tow = new Tow();
    public RescueTrial rescue = new RescueTrial();
    public SandPlumes slough;
    public bool training = false;
    public bool joining_rescue = false;
    public int return_layout = 0;
    public double rescue_best = 0.0;
    public int rescue_count = 0;
    private WakeField _wakes;
    private WashSurface _wash;
    private CoastalWater _ocean;
    internal void WaterOptics(bool enabled)
    {
        _wash?.SetOptics(enabled);
        _ocean?.SetOptics(enabled);
    }
    internal void WaterAt(double time)
    {
        _wash?.Display(time);
        _ocean?.Sync(this, time);
        _wakes?.Sync(this, time);
        time += sand.sky_offset;
        foreach (var field in fields) field.As<GroundMesh>().TimeSurf(time);
    }
    public DesertSky desert = new DesertSky();
    public RideControls controls = new RideControls();
    public Node2D ui;
    public GameUpdates updates = new GameUpdates();
    public GArray views = new GArray();
    public GArray panels = new GArray();
    // Typed and script-facing views share the same Godot array. The typed
    // indexer avoids a finalizable Variant copy on each object read.
    internal readonly Godot.Collections.Array<Machine> Riders = new();
    public GArray riders => (GArray)Riders;
    internal readonly Godot.Collections.Array<GroundMesh> Fields = new();
    public GArray fields => (GArray)Fields;
    public Outposts outposts;
    public LivingDesert life;
    public DesertMap landscape = new DesertMap();
    internal readonly Godot.Collections.Array<ChaseCamera> Cameras = new();
    public GArray cameras => (GArray)Cameras;
    public RearView rear_view = new RearView();
    internal readonly (Vector2 Pan, bool Rear)[] Look = new (Vector2, bool)[2];
    internal readonly Godot.Collections.Array<WheelSpray> Plumes = new();
    public GArray plumes => (GArray)Plumes;
    internal readonly Godot.Collections.Array<EngineSound> Motors = new();
    public GArray motors => (GArray)Motors;
    public int sound_start_frame = 0;
    internal readonly Godot.Collections.Array<VehicleRig> Rigs = new();
    public GArray rigs => (GArray)Rigs;
    public int active = 1;
    public GArray markers = new GArray();
    public bool high = true;
    public bool audio_on = true;
    public bool shake = true;
    public static readonly GArray VIBRATION_LABELS = new GArray { "Off", "Light", "Adaptive", "Strong" };
    public GArray feedback = new GArray { new ControllerFeedback(), new ControllerFeedback() };
    public int vibration = 2;
    public bool worms = false;
    public Hunt hunt = new Hunt();
    public bool air_assist = true;
    public bool classic = true;
    public bool hud = true;
    public int hud_owner = RideControls.NONE;
    public double hud_seconds = 0.0;
    public double best = 0.0;
    public double best_run = 0.0;
    public double mileage = 0.0;
    public double menu_time = 0.0;
    public string status = "";
    public double status_time = 0.0;
    public string store_path;
    public bool demo = false;
    public bool closing = false;
    public RideAtlas atlas = new RideAtlas();
    public GarageMenu home = new GarageMenu();
    public RidePreferences prefs = new RidePreferences();
    public ConfigFile config = new ConfigFile();
    // Compile first-use vehicle and terrain methods during loading. Keep the
    // throwaway contact patch out of saves, shared worlds and the ride clock.
    public static bool simulation_warm = false;

    public RideGame()
    {
        mode = RideGame.Mode.GARAGE;
        from_mode = RideGame.Mode.GARAGE;
        ui = GD.Load<GDScript>("res://src/ui/ui.gd").New().As<Node2D>();
        store_path = "user://riders.cfg";
    }

    public static void _warm_simulation()
    {
        if (simulation_warm)
        {
            return;
        }
        Sand patch = new Sand();
        Machine bike = new Machine(patch);
        bike.spawn(Vector2.Zero);
        double DT = 1.0 / 120.0;
        for (int i = 0; i < 36; i++)
        {
            bike.classic = i % 2 == 0;
            bike.step(DT, .9, 0.0, .12, 0.0, 0.0, false);
            patch.settle(DT);
        }
        // The first recovery excavates both wheel ruts and their spoil bank.
        // Run the same code on the disposable patch while the cover is up.
        var quad = new Machine(patch, Machine.UTILITY);
        quad.spawn(Vector2.Zero);
        quad.bury_for_rescue();
        simulation_warm = true;
    }

    public override void _Ready()
    {
        bool verify = OS.GetCmdlineUserArgs().Contains("--verify");
        if (verify)
        {
            demo = true;
        }
        var steps = new LoadingSteps();
        bool render = DisplayServer.GetName() != "headless";
        if (Interactive) PrepareAssets(steps);
        steps.Add("Restoring your ride", 4, ReadProfile);
        steps.Add("Preparing the sky", 6, () => { AddChild(desert); desert.SurveyGround(sand); });
        if (render)
        {
            if (!Interactive) steps.Add("Preparing the suspension", 5, _warm_simulation);
            steps.Add("Placing camps", 4, PrepareCamps);
            steps.Add("Bringing in wildlife", 5, () => desert.AddChild(life = new LivingDesert()));
            steps.Add("Filling the waterways", 5, PrepareWater);
            steps.Add("Shaping the cliffs", 4, () => desert.AddChild(CoastalBluffs.Build(sand.region_height_texture())));
        }
        steps.Add("Setting up the garage", 3, PrepareGarage);
        steps.Add("Tuning engines", 3, EngineSound.buses);
        if (render) steps.Add("Setting up cameras", 3, PrepareViews);
        if (Interactive)
        {
            var tracks = new TrackAtlas();
            tracks.Allocate(steps);
            steps.Add("Preparing the ground", 8, () => SyncTerrainViews(tracks));
        }
        steps.Add("Preparing the vehicle", 7, OpenGarage);
        if (Interactive)
        {
            PreparePreviews(steps);
            steps.Add("Lighting the garage", 6, WaitForDraws());
            BeginLoading(steps);
            return;
        }
        while (!steps.Advance()) { }
        if (verify) Callable.From(() => RideProbe.verify(this)).CallDeferred();
    }

    private void ReadProfile()
    {
        for (int i = 0; i < 2; i++)
        {
            for (int model = 0; model < RIDES.Count; model++)
            {
                builds[i].AsGodotArray().Add(new GArray { 0, 0, 0, 0, 0 });
                trims[i].AsGodotArray().Add(new GArray { 0, 0, 0, 0 });
            }
        }
        if (!demo)
        {
            updates.connect_launcher(this);
            controls.binds.read(KeyBindings.FILE);
            trails = new TrailStore(store_path);
            event_profile = store_path;
            GetTree().AutoAcceptQuit = false;
        }
        if (!demo && config.Load(store_path) == Error.Ok)
        {
            layout = Math.Clamp(config.GetValue("game", "layout", 0).AsInt32(), 0, 2);
            for (int k = 0; k < 2; k++)
            {
                selection[k] = Math.Clamp(config.GetValue("game", "vehicle" + k.ToString(), k).AsInt32(), 0, RIDES.Count - 1);
                for (int model = 0; model < RIDES.Count; model++)
                {
                    Variant saved = config.GetValue("workshop", string.Format(CultureInfo.InvariantCulture, "r{0}_model{1}", k, model), new GArray());
                    if (saved.VariantType == Variant.Type.Array && new GArray { 4, PARTS.Count }.Contains(saved.AsGodotArray().Count))
                    {
                        for (int slot = 0; slot < saved.AsGodotArray().Count; slot++)
                        {
                            builds[k].AsGodotArray()[model].AsGodotArray()[slot] = Math.Clamp(saved.AsGodotArray()[slot].AsInt32(), 0, CHOICES[slot].AsGodotArray().Count - 1);
                        }
                    }
                    Variant trim = config.GetValue("custom", string.Format(CultureInfo.InvariantCulture, "r{0}_model{1}", k, model), new GArray());
                    if (trim.VariantType == Variant.Type.Array && trim.AsGodotArray().Count == TRIM.Count)
                    {
                        for (int part = 0; part < TRIM.Count; part++)
                        {
                            trims[k].AsGodotArray()[model].AsGodotArray()[part] = Math.Clamp(trim.AsGodotArray()[part].AsInt32(), 0, FINISHES[part].AsGodotArray().Count - 1);
                        }
                    }
                }
            }
            @event.restore(config);
            weather = Math.Clamp(config.GetValue("game", "weather", 0).AsInt32(), 0, WEATHER.Count - 1);
            trophies = Math.Clamp(config.GetValue("playground", "badges", 0).AsInt32(), 0, 3);
            int savedSite = config.GetValue("game", "site", 0).AsInt32();
            site = savedSite == MARKED ? MARKED : Places.Get(savedSite).Id;
            high = config.GetValue("game", "high", true).AsBool();
            compact = config.GetValue("game", "compact", false).AsBool();
            air_assist = config.GetValue("game", "air_assist", true).AsBool();
            classic = config.GetValue("game", "classic", true).AsBool();
            shake = config.GetValue("game", "shake", true).AsBool();
            vibration = Math.Clamp(config.GetValue("game", "vibration", shake ? 2 : 0).AsInt32(), 0, 3);
            worms = config.GetValue("game", "worms", false).AsBool();
            audio_on = config.GetValue("game", "audio", true).AsBool();
            best = config.GetValue("stats", "air", 0.0).AsDouble();
            best_run = config.GetValue("stats", "speed", 0.0).AsDouble();
            mileage = config.GetValue("stats", "distance", 0.0).AsDouble();
            rescue_best = config.GetValue("stats", "rescue_best", 0.0).AsDouble();
            rescue_count = config.GetValue("stats", "rescues", 0).AsInt32();
            rescue_times[0] = rescue_best;
            foreach (int k in new int[] { 1, 2 })
            {
                rescue_times[k] = config.GetValue("stats", $"tow{k}", 0.0);
            }
        }
        pit.load_book(config);
        atlas.load_data(config);
        restore_tracks();
    }

    private void PrepareCamps()
    {
        outposts = new Outposts();
        desert.AddChild(outposts);
        outposts.sync(sand);
        desert.AddChild(Slipcrest.World.Boulders.Build());
    }

    private void PrepareWater()
    {
        desert.AddChild(_wakes = new WakeField());
        desert.AddChild(_wash = new WashSurface(_wakes));
        desert.AddChild(_ocean = new CoastalWater());
        _ocean.Setup(sand, _wakes);
    }

    private void PrepareGarage()
    {
        desert.AddChild(tow);
        desert.AddChild(rescue);
        desert.AddChild(@event);
        desert.AddChild(bay);
        rescue.Visible = false;
        desert.quality(high);
        if (!demo)
        {
            prefs.read(config);
            prefs.prepare(this);
        }
    }

    private void PrepareViews()
    {
        slough = new SandPlumes();
        desert.AddChild(slough);
        for (int i = 0; i < 2; i++)
        {
            SubViewport view = new SubViewport();
            view.World3D = GetViewport().World3D;
            view.RenderTargetUpdateMode = SubViewport.UpdateMode.Disabled;
            AddChild(view);
            views.Add(view);
            ChaseCamera cam = new ChaseCamera();
            cam.slot = i;
            view.AddChild(cam);
            cam.Current = true;
            cameras.Add(cam);
            TextureRect panel = new TextureRect();
            panel.Texture = view.GetTexture();
            panel.ExpandMode = TextureRect.ExpandModeEnum.IgnoreSize;
            panel.MouseFilter = Control.MouseFilterEnum.Ignore;
            AddChild(panel);
            panels.Add(panel);
        }
    }

    private void OpenGarage()
    {
        ui.Set("game", this);
        AddChild(ui);
        Godot.Input.MouseMode = Godot.Input.MouseModeEnum.Hidden;
        Godot.Input.Singleton.Connect("joy_connection_changed", new Callable(this, nameof(device_changed)));
        GetViewport().SizeChanged += resize;
        garage();
        _initialized = true;
    }

    public bool save_stats()
    {
        if (demo)
        {
            return true;
        }
        prefs.store(config);
        atlas.save(config);
        pit.save_book(config);
        if (session.playing)
        {
            // Only the local journal changes during an online ride. All garage
            // and world values still come from the pre-session snapshot.
            return config.Save(store_path) == Error.Ok;
        }
        config.SetValue("game", "layout", training ? return_layout : layout);
        config.SetValue("game", "site", site);
        if (config.HasSectionKey("game", "seed")) config.EraseSectionKey("game", "seed");
        for (int k = 0; k < 2; k++)
        {
            config.SetValue("game", "vehicle" + k.ToString(), selection[k].AsInt32());
            for (int model = 0; model < RIDES.Count; model++)
            {
                config.SetValue("workshop", string.Format(CultureInfo.InvariantCulture, "r{0}_model{1}", k, model), builds[k].AsGodotArray()[model].AsGodotArray());
                config.SetValue("custom", string.Format(CultureInfo.InvariantCulture, "r{0}_model{1}", k, model), trims[k].AsGodotArray()[model].AsGodotArray());
            }
        }
        config.SetValue("game", "weather", weather);
        config.SetValue("playground", "badges", trophies);
        @event.store(config);
        config.SetValue("game", "vibration", vibration);
        config.SetValue("game", "worms", worms);
        config.SetValue("game", "audio", audio_on);
        config.SetValue("game", "high", high);
        config.SetValue("game", "compact", compact);
        config.SetValue("game", "shake", shake);
        config.SetValue("game", "air_assist", air_assist);
        config.SetValue("game", "classic", classic);
        config.SetValue("stats", "air", best);
        config.SetValue("stats", "speed", best_run);
        config.SetValue("stats", "distance", mileage);
        config.SetValue("stats", "rescue_best", rescue_times[0].AsDouble());
        foreach (int k in new int[] { 1, 2 })
        {
            config.SetValue("stats", $"tow{k}", rescue_times[k].AsDouble());
        }
        config.SetValue("stats", "rescues", rescue_count);
        if (config.Save(store_path) != Error.Ok)
        {
            notify_user("Could not save records");
            return false;
        }
        return true;
    }

    public override void _ExitTree()
    {
        if (_steps != null) RenderingServer.FramePostDraw -= OnDrawn;
        session.link.stop();
        if (!_initialized)
        {
            foreach (Node node in new Node[] { desert, tow, rescue, @event, bay, ui })
                if (IsInstanceValid(node) && node.GetParent() == null) node.Free();
            return;
        }
        save_tracks();
        save_stats();
    }

    public bool save_tracks()
    {
        if (trails != null && !demo && !training && !session.playing && !trails.save(sand, saved_marks))
        {
            notify_user("Could not save tracks");
            return false;
        }
        return true;
    }

    public void restore_tracks()
    {
        saved_marks = new GArray();
        if (trails != null && !demo)
        {
            if (trails.restore(sand, Math.Clamp(config.GetValue("game", "seed", 0).AsInt32(), 0, 999999)))
            {
                saved_marks = trails.marks.Duplicate(true);
            }
            else
            {
                notify_user("Track file unreadable  •  Starting on fresh sand");
            }
        }
        if (site == MARKED && !marked_available())
        {
            site = Places.Launch;
        }
    }

    public bool marked_available()
    {
        return saved_marks.Count == (layout != 0 ? 2 : 1);
    }

    public void shutdown() => shutdown(0);
    public async void shutdown(int code)
    {
        if (closing)
        {
            return;
        }
        closing = true;
        SetProcess(false);
        SetPhysicsProcess(false);
        SetProcessInput(false);
        // Give the mixer time to release its paused audio streams before the tree exits.
        if (life != null)
        {
            life.wings.StreamPaused = false;
            life.wings.Stop();
        }
        foreach (Variant engineValue in motors)
        {
            EngineSound engine = engineValue.As<EngineSound>();
            engine.stop();
        }
        if (motors.Count != 0)
        {
            await ToSignal(GetTree().CreateTimer(.23), "timeout");
        }
        GetTree().Quit(code);
    }

    public override void _Notification(int what)
    {
        if ((what == NotificationWMCloseRequest || what == NotificationWMGoBackRequest) && !demo)
        {
            shutdown();
        }
        if (what == NotificationApplicationFocusOut && mode is Mode.RIDE or Mode.REPLAY && !demo && !loading)
        {
            pause_ride();
        }
    }
}
