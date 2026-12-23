#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Camera;
using Slipcrest.Delivery;
using Slipcrest.Gameplay;

namespace Slipcrest.Runtime;

public partial class CopperGame : Node
{
    // Copper Run uses the same vehicle physics as free ride. It owns a
    // separate workshop profile and returns to the garage on the same process.
    public static readonly PackedScene Game = GD.Load<PackedScene>("res://src/main.tscn");
    public CopperRoom online = new CopperRoom();
    public DeliveryRoute route;
    public FieldGames play;
    public Works works;
    public EngineSound other_motor;
    public int axis_deadline = 0;
    public bool menu_hold = false;
    public RideGame g;
    public DispatchTour film;
    public bool driving = false;
    public bool paused = false;
    public bool pause_on_focus_loss = true;
    public bool late = false;
    public int pad = -2;
    public bool reduced = false;
    public bool film_reduced = false;
    public bool ride_reduced = true;
    public Node2D hud;
    public bool ending = false;
    public int hold = 4;
    public int loops = 0;

    public override void _Ready()
    {
        GetTree().AutoAcceptQuit = false;
        g = Game.Instantiate<RideGame>();
        g.demo = true;
        AddChild(g);
        if (DisplayServer.GetName() == "headless" || OS.GetCmdlineUserArgs().Contains("--verify"))
        {
            if (!OS.GetCmdlineUserArgs().Contains("--verify"))
            {
                Callable.From(() => RideProbe.verify(g)).CallDeferred();
            }
            return;
        }
        // Retain native 1080p when it fits. Never hide the bottom controls
        // underneath the desktop dock on smaller displays.
        Window win = GetWindow();
        if (win.Mode == Window.ModeEnum.Windowed && !win.Unfocusable)
        {
            Rect2I area = DisplayServer.ScreenGetUsableRect(win.CurrentScreen);
            int fit = Math.Min((area.Size.X - 24) / 16, (area.Size.Y - 64) / 9);
            if (fit > 0 && (win.Size.Y > area.Size.Y - 48 || win.Size.X > area.Size.X))
            {
                win.Size = new Vector2I(16, 9) * fit;
                win.Position = area.Position + (area.Size - win.Size) / 2;
            }
        }
        g.compact = false;
        route = CopperRun.create();
        CopperRun.attach(route, g);
        works = new Works();
        g.desert.AddChild(works);
        works.start(g, route);
        other_motor = new EngineSound();
        AddChild(other_motor);
        play = new FieldGames();
        play.init(g, route, works);
        online.setup(g, play, route, works);
        if (GetTree().CurrentScene == this && !OS.GetCmdlineUserArgs().Contains("--test-ride"))
        {
            play.restore("user://copper-garage.json");
            g.controls.binds.read(KeyBindings.FILE);
            // Use the garage controls and audio mix without importing world,
            // event or workshop state from the other game mode.
            ConfigFile settings = new ConfigFile();
            if (settings.Load(g.store_path) == Error.Ok)
            {
                g.prefs.read(settings);
                ride_reduced = g.prefs.values[4].AsInt32() != 0;
                g.audio_on = settings.GetValue("game", "audio", true).AsBool();
                g.air_assist = settings.GetValue("game", "air_assist", true).AsBool();
                g.vibration = Math.Clamp(settings.GetValue("game", "vibration", 2).AsInt32(), 0, 3);
            }
        }
        hud = GD.Load<GDScript>("res://src/ui/dune_overlay.gd").New().As<Node2D>();
        hud.Set("showcase", this);
        AddChild(hud);
        late = OS.GetCmdlineUserArgs().Contains("--sunset");
        Godot.Collections.Array<int> devices = Godot.Input.GetConnectedJoypads();
        if (devices.Count > 0)
        {
            pad = devices[0];
        }
        // A device change in this single-rider preview must never put the
        // hidden multiplayer menu into its own paused state.
        if (Godot.Input.Singleton.IsConnected("joy_connection_changed", new Callable(g, nameof(g.device_changed))))
        {
            Godot.Input.Singleton.Disconnect("joy_connection_changed", new Callable(g, nameof(g.device_changed)));
        }
        Godot.Input.Singleton.Connect("joy_connection_changed", new Callable(this, nameof(connection)));
        bool from_garage = GetTree().HasMeta("copper_input") && GetTree().CurrentScene == this;
        if (from_garage)
        {
            pad = GetTree().GetMeta("copper_input").AsInt32();
            GetTree().RemoveMeta("copper_input");
            if (pad < 0)
            {
                pad = -2;
            }
        }
        start(from_garage);
        if (from_garage && GetTree().HasMeta("copper_start"))
        {
            string destination = GetTree().GetMeta("copper_start").AsString();
            GetTree().RemoveMeta("copper_start");
            if (destination == "Red Basin MX")
            {
                play.visit(FieldGames.MX);
                g.update_scene(0.0);
                works.render_live(g, 0.0);
            }
            else if (destination == "Parks & games")
            {
                panel(2);
            }
            else if (destination == "Online events")
            {
                panel(4);
            }
        }
        if (OS.GetCmdlineUserArgs().Contains("--test-ride"))
        {
            CallDeferred("test_ride");
        }
    }

    public async void test_ride()
    {
        pause_on_focus_loss = false;
        bool initial_light = late;
        int frames = 0;
        long mark = (long)Time.GetTicksMsec();
        while (loops == 0 && (long)Time.GetTicksMsec() - mark < 55000)
        {
            await ToSignal(GetTree(), "process_frame");
            frames += 1;
        }
        double span = ((long)Time.GetTicksMsec() - mark) * .001;
        GD.Print("COPPER RUN film ", GetWindow().Size, " frames ", frames, " in ", span, "s");
        bool ok = loops > 0 && late != initial_light;
        InputEventKey @event = new InputEventKey();
        @event.Pressed = true;
        @event.Keycode = Key.Enter;
        _Input(@event);
        @event = new InputEventKey();
        @event.PhysicalKeycode = Key.W;
        @event.Keycode = Key.W;
        @event.Pressed = true;
        Godot.Input.ParseInputEvent(@event);
        for (int i = 0; i < 10; i++)
        {
            await ToSignal(GetTree(), "process_frame");
        }
        frames = 0;
        mark = (long)Time.GetTicksMsec();
        while ((long)Time.GetTicksMsec() - mark < 6000)
        {
            await ToSignal(GetTree(), "process_frame");
            frames += 1;
        }
        span = ((long)Time.GetTicksMsec() - mark) * .001;
        GD.Print("COPPER RUN manual ", GetWindow().Size, " scale ", g.prefs.scale, " ", frames, " frames in ", span, "s");
        @event.Pressed = false;
        Godot.Input.ParseInputEvent(@event);
        ok = ok && driving && g.riders[0].As<Machine>().total > 1.0;
        GD.Print("COPPER RUN ", ok ? "PASS" : "FAIL", " ride ", g.riders[0].As<Machine>().total);
        close(ok ? 0 : 1);
    }

    public void start(bool manual)
    {
        driving = manual;
        reduced = manual ? ride_reduced : film_reduced;
        film = new DispatchTour();
        g.cameras[0].As<ChaseCamera>().portrait(0.0);
        g.cameras[0].As<ChaseCamera>().mode = 0;
        play.screen = 0;
        if (other_motor != null)
        {
            other_motor.set_frozen(!driving);
        }
        play.activity = -1;
        works.ring.Visible = false;
        film.setup(g, route, works);
        if (driving)
        {
            play.install();
        }
        g.controls.slots[0] = pad;
        g.cameras[0].As<ChaseCamera>().initialized = false;
        apply_light();
        quality();
        hold = 4;
        hud.Visible = true;
        hud.Set("hints", 5.0);
        if (!driving)
        {
            film.present(0.0);
        }
        else
        {
            g.update_scene(0.0);
            works.render_live(g, 0.0);
        }
    }

    public void quality()
    {
        if (!reduced)
        {
            g.prefs.fallback = false;
        }
        g.prefs.district_view = true;
        g.prefs.scale = reduced ? RidePreferences.BALANCED : 1.0;
        g.prefs.apply_scale(g);
    }

    public void apply_light()
    {
        g.weather = late ? 1 : 0;
        g.desert.conditions(g.weather, 0.0, g.riders);
        g.rigs[0].As<VehicleRig>().headlights(late);
    }

    public void connection(int id, bool connected)
    {
        if (connected && pad < 0)
        {
            pad = id;
        }
        else if (!connected && id == pad)
        {
            pad = -2;
            if (driving)
            {
                pause(true);
            }
        }
        g.controls.slots[0] = pad;
    }

    public void pause(bool on)
    {
        paused = on;
        if (other_motor != null)
        {
            other_motor.set_frozen(on || !driving);
        }
        if (paused)
        {
            hud.Visible = true;
        }
        foreach (Variant engineValue in g.motors)
        {
            EngineSound engine = engineValue.As<EngineSound>();
            engine.set_frozen(on);
        }
        if (g.life != null)
        {
            g.life.wings.StreamPaused = on;
        }
    }

    public override void _Notification(int what)
    {
        if (hud == null || ending)
        {
            return;
        }
        if (new GArray { NotificationWMCloseRequest, NotificationWMGoBackRequest }.Contains(what))
        {
            close();
        }
        else if (what == NotificationApplicationFocusOut && driving && pause_on_focus_loss)
        {
            pause(true);
        }
    }

    public async void return_to_garage()
    {
        if (ending || online.active)
        {
            return;
        }
        if (!play.save())
        {
            panel(3);
            return;
        }
        ending = true;
        g.stop_rumble();
        if (other_motor != null)
        {
            other_motor.stop();
        }
        foreach (Variant motorValue in g.motors)
        {
            EngineSound motor = motorValue.As<EngineSound>();
            motor.stop();
        }
        if (g.life != null)
        {
            g.life.wings.StreamPaused = false;
            g.life.wings.Stop();
        }
        SceneTree tree = GetTree();
        await ToSignal(tree.CreateTimer(.25), "timeout");
        if (tree.ChangeSceneToPacked(Game) != Error.Ok)
        {
            ending = false;
            start(true);
        }
    }

    public void close() => close(0);
    public void close(int code)
    {
        if (ending)
        {
            return;
        }
        ending = true;
        play.save();
        if (online.active)
        {
            g.session.close(g);
        }
        g.stop_rumble();
        if (other_motor != null)
        {
            other_motor.stop();
        }
        if (g.life != null)
        {
            g.life.wings.StreamPaused = false;
            g.life.wings.Stop();
        }
        g.shutdown(code);
    }

    public override void _Input(InputEvent e)
    {
        if (hud != null && play.screen > 0 && e is InputEventJoypadMotion && ((InputEventJoypadMotion)e).Axis == JoyAxis.LeftY)
        {
            if (Math.Abs(((InputEventJoypadMotion)e).AxisValue) < .35)
            {
                menu_hold = false;
            }
            else if (Math.Abs(((InputEventJoypadMotion)e).AxisValue) > .68 && (!menu_hold || (long)Time.GetTicksMsec() >= axis_deadline))
            {
                pad = e.Device;
                navigate((int)(((InputEventJoypadMotion)e).AxisValue > 0.0 ? Key.Down : Key.Up), -1);
                axis_deadline = (int)((long)Time.GetTicksMsec() + (menu_hold ? 132 : 380));
                menu_hold = true;
            }
            return;
        }
        if (hud == null || ending || !e.IsPressed() || e.IsEcho())
        {
            return;
        }
        int key = 0;
        int button = -1;
        if (e is InputEventKey)
        {
            key = (int)((InputEventKey)e).Keycode;
            pad = -2;
        }
        else if (e is InputEventJoypadButton)
        {
            button = (int)((InputEventJoypadButton)e).ButtonIndex;
            pad = e.Device;
        }
        else
        {
            return;
        }
        g.controls.slots[0] = pad;
        if ((Key)key == Key.F11)
        {
            g.press(pad, "fullscreen");
            return;
        }
        if (driving && play.screen > 0)
        {
            navigate(key, button);
            return;
        }
        if (driving && !paused && (Key)key == Key.O)
        {
            panel(4);
            return;
        }
        if (driving && !paused && (new GArray { (int)Key.Tab, (int)Key.M, (int)Key.T, (int)Key.P }.Contains(key) || (JoyButton)button == JoyButton.Start))
        {
            panel((Key)key == Key.T ? 3 : ((Key)key == Key.P ? 2 : 1));
            return;
        }
        if ((Key)key == Key.Escape || (JoyButton)button == JoyButton.Start)
        {
            if (paused)
            {
                pause(false);
            }
            else if (driving)
            {
                panel(online.active ? 4 : 1);
            }
            else
            {
                return_to_garage();
            }
            return;
        }
        if ((Key)key == Key.Space || (JoyButton)button == JoyButton.RightStick)
        {
            pause(!paused);
            return;
        }
        if ((Key)key == Key.H || (JoyButton)button == JoyButton.Back)
        {
            hud.Visible = !hud.Visible;
            return;
        }
        if ((Key)key == Key.L || (JoyButton)button == JoyButton.LeftStick)
        {
            if (online.active)
            {
                return;
            }
            late = !late;
            apply_light();
            hud.Set("hints", 3.0);
            return;
        }
        // D-pad left and right double as steering in free ride.
        if ((Key)key == Key.F || ((JoyButton)button == JoyButton.DpadRight && (!driving || paused)))
        {
            reduced = !reduced;
            if (driving)
            {
                ride_reduced = reduced;
            }
            else
            {
                film_reduced = reduced;
            }
            quality();
            hud.Set("hints", 3.0);
            return;
        }
        if ((Key)key == Key.Enter || (Key)key == Key.KpEnter || (JoyButton)button == JoyButton.A)
        {
            if (paused)
            {
                pause(false);
            }
            else if (!driving)
            {
                start(true);
            }
            return;
        }
        if (driving && !paused)
        {
            if ((Key)key == Key.C || (JoyButton)button == JoyButton.X)
            {
                g.press(pad, "cam");
            }
            if ((Key)key == Key.R || (JoyButton)button == JoyButton.Y)
            {
                if (online.locked())
                {
                    Rally r = ((RoomRide)g.session).rally;
                    if (r.kind == Rally.MOTO && r.phase == Rally.LIVE)
                    {
                        int gate = r.circuit.passed;
                        Vector2 p = BasinMx.gate(gate);
                        Vector2 axis = BasinMx.tangent(gate);
                        ((RoomRide)g.session).epoch += 1;
                        ((RoomRide)g.session).arrival = .6;
                        g.clear_fall(0);
                        g.riders[0].As<Machine>().spawn(p, Math.Atan2(axis.X, axis.Y));
                        r.circuit.previous = p;
                        g.cameras[0].As<ChaseCamera>().initialized = false;
                    }
                    return;
                }
                g.press(pad, "reset");
                if (play.activity == FieldGames.MX)
                {
                    play.visit(FieldGames.MX);
                }
                play.style = new RaceRun();
            }
        }
    }

    public override void _PhysicsProcess(double dt)
    {
        if (hud == null || ending || (paused && !online.live) || hold > 0)
        {
            return;
        }
        if (driving)
        {
            GArray drive = paused ? g.session.parked_input(g.riders[0].As<Machine>()) : g.controls.poll(0);
            g.advance(dt, new GArray { drive });
            CopperRun.tick(route, g, dt);
            play.step(dt);
        }
        else if (film.ticks < DispatchTour.LENGTH)
        {
            film.drive();
        }
    }

    public override void _Process(double dt)
    {
        if (hud == null || ending)
        {
            return;
        }
        if (driving && reduced && GetTree().CurrentScene == this)
        {
            g.prefs.present(g);
        }
        if (online.active)
        {
            bool was_online = online.live;
            online.tick(dt);
            if (online.live != was_online || !online.active)
            {
                late = g.weather == 1;
                apply_light();
                quality();
                g.controls.slots[0] = pad;
                play.row = 0;
                panel(4);
            }
            if (online.live && play.screen == 4)
            {
                play.row = Math.Min(play.row, online.labels().Count - 1);
            }
        }
        if (paused)
        {
            if (online.live)
            {
                // Menus stop local throttle. The other riders and the clock continue.
                g.update_scene(Math.Min(dt, .08));
                works.render_live(g, dt);
            }
            if (play.screen == 3)
            {
                workshop_camera(dt);
            }
            hud.QueueRedraw();
            return;
        }
        if (hold > 0)
        {
            hold -= 1;
        }
        if (driving)
        {
            g.update_scene(Math.Min(dt, .08));
            works.render_live(g, dt);
            traffic_audio(Math.Min(dt, .08));
        }
        else
        {
            film.present(Math.Min(dt, .08));
            if (film.ticks >= DispatchTour.LENGTH)
            {
                loops += 1;
                late = !late;
                start(false);
            }
        }
        hud.Set("hints", Math.Max(0.0, hud.Get("hints").AsDouble() - dt));
        hud.QueueRedraw();
    }

    public void panel(int page)
    {
        int old = play.screen;
        if (page != 4)
        {
            online.entering = false;
        }
        if (page == 4)
        {
            g.menu_pad = pad;
        }
        play.screen = page;
        play.row = 0;
        // The workshop previews the assembled vehicle at its real location.
        if (page == 1)
        {
            route.Chart(g.sand.soil);
        }
        if (old == 3 && page != 3)
        {
            play.save();
            g.cameras[0].As<ChaseCamera>().initialized = false;
            g.cameras[0].As<ChaseCamera>().portrait(0.0);
            g.update_scene(0.0);
        }
        if (page == 3)
        {
            play.orbit = .76;
        }
        pause(page != 0);
        hud.Visible = true;
        hud.Set("hints", 2.8);
        menu_hold = false;
    }

    public void navigate(int key, int button)
    {
        int page = play.screen;
        if (page == 4 && online.entering)
        {
            invite_input(key, button);
            return;
        }
        if ((Key)key == Key.O)
        {
            panel(page != 4 ? 4 : 0);
            return;
        }
        if (new GArray { (int)Key.Escape, (int)Key.M }.Contains(key) || new GArray { (int)JoyButton.B, (int)JoyButton.Start }.Contains(button))
        {
            panel(0);
            return;
        }
        if ((Key)key == Key.T)
        {
            panel(page != 3 ? 3 : 0);
            return;
        }
        if ((Key)key == Key.P)
        {
            panel(page != 2 ? 2 : 0);
            return;
        }
        if (new GArray { (int)Key.Tab, (int)Key.E }.Contains(key) || (JoyButton)button == JoyButton.RightShoulder)
        {
            panel(1 + page % 4);
            return;
        }
        if ((Key)key == Key.Q || (JoyButton)button == JoyButton.LeftShoulder)
        {
            panel(1 + Mathf.PosMod(page - 2, 4));
            return;
        }
        int size = new GArray
        {
            0,
            hud.Get("ROWS").AsGodotArray().Count,
            FieldGames.MENU.Count,
            FieldGames.TRIM.Count,
            page == 4 ? online.labels().Count : 0
        }[page].AsInt32();
        if (new GArray { (int)Key.Down, (int)Key.S }.Contains(key) || (JoyButton)button == JoyButton.DpadDown)
        {
            play.row = (play.row + 1) % size;
            return;
        }
        if (new GArray { (int)Key.Up, (int)Key.W }.Contains(key) || (JoyButton)button == JoyButton.DpadUp)
        {
            play.row = Mathf.PosMod(play.row - 1, size);
            return;
        }
        bool yes = new GArray { (int)Key.Enter, (int)Key.KpEnter }.Contains(key) || (JoyButton)button == JoyButton.A;
        bool left = new GArray { (int)Key.Left, (int)Key.A }.Contains(key) || (JoyButton)button == JoyButton.DpadLeft;
        bool right = new GArray { (int)Key.Right, (int)Key.D }.Contains(key) || (JoyButton)button == JoyButton.DpadRight;
        if (page == 4)
        {
            if (left || right || yes)
            {
                online_choice(play.row, left ? -1 : (right ? 1 : 0));
            }
            return;
        }
        if (online.active && ((page == 1 && play.row != 0) || page == 2 || (page == 3 && online.locked())))
        {
            if (yes || left || right)
            {
                online.status = page == 3 ? "Finish or withdraw before tuning" : "Use room challenges while online";
                panel(4);
            }
            return;
        }
        if (page == 3)
        {
            if (left || right || (yes && play.row == size - 1))
            {
                play.edit(left ? -1 : 1);
                play.orbit = .76;
            }
            else if (yes)
            {
                panel(0);
            }
            return;
        }
        if (!yes)
        {
            return;
        }
        int sel = play.row;
        if (page == 1 && sel == hud.Get("ROWS").AsGodotArray().Count - 1)
        {
            return_to_garage();
            return;
        }
        panel(0);
        if (page == 2)
        {
            play.visit(sel);
        }
        else if (sel == 0)
        {
            return;
        }
        else if (sel <= 4)
        {
            play.visit(sel == 4 ? 0 : 6);
            if (new GArray { 2, 3 }.Contains(sel))
            {
                CopperRun.drop(route, g, sel - 1);
            }
        }
        else if (sel == 5)
        {
            start(true);
        }
        else
        {
            start(false);
        }
        if (driving)
        {
            g.update_scene(0.0);
            works.render_live(g, 0.0);
        }
    }

    public void workshop_camera(double dt)
    {
        play.orbit += dt * .24;
        Machine m = g.riders[0].As<Machine>();
        ChaseCamera camera = g.cameras[0].As<ChaseCamera>();
        double scale_m = new GArray { 4.0, 4.3, 6.2, 4.2, 6.53, 8.25, 9.12 }[play.car].AsDouble();
        Vector3 @out = new Vector3((float)Math.Sin(play.orbit), 0.0f, (float)Math.Cos(play.orbit)).Rotated(Vector3.Up, (float)Math.Atan2(m.basis.Z.X, m.basis.Z.Z));
        Vector3 side = @out.Cross(Vector3.Up);
        Vector3 p = m.p + Vector3.Up * (float)(play.car != 6 ? .24 : .47);
        Vector3 eye = p + @out * (float)scale_m + Vector3.Up * (float)scale_m * .166f;
        eye.Y = (float)Math.Max(g.sand.height(eye.X, eye.Z) + .8, eye.Y);
        camera.GlobalPosition = eye;
        camera.LookAt(p + side * (float)scale_m * .224f, Vector3.Up);
        camera.Fov = 34.0f;
        camera.portrait(scale_m);
    }

    public void traffic_audio(double dt)
    {
        Machine m = g.riders[0].As<Machine>();
        double radius = route.truck_pos.DistanceTo(new Vector2(m.p.X, m.p.Z));
        if (other_motor.players.Count == 0)
        {
            if (radius > 77.0)
            {
                return;
            }
            other_motor.setup(Machine.TRUCK, -1);
        }
        Machine car = works.chassis;
        car.throttle = route.waiting ? 0.0 : Math.Min(1.0, route.truck_speed * .054);
        car.rpm = Mathf.Lerp(car.rpm, 1280.0 + route.truck_speed * 205.0, 1.0 - Math.Exp(-dt * 4.3));
        if (radius < 82.0)
        {
            other_motor.spatial(m, car, g.cameras[0].As<ChaseCamera>().Basis.X, dt);
        }
        other_motor.mix_engine(car, dt, g.audio_on, .69 * (1.0 - Mathf.SmoothStep(1.0, 77.0, radius)) / (1.0 + radius * .072));
    }

    public void invite_input(int key, int button)
    {
        if (new GArray { (int)Key.Escape, (int)Key.O }.Contains(key) || new GArray { (int)JoyButton.B, (int)JoyButton.Start }.Contains(button))
        {
            online.entering = false;
            return;
        }
        if (new GArray { (int)Key.Enter, (int)Key.KpEnter }.Contains(key) || (JoyButton)button == JoyButton.A)
        {
            online.start(online.digits);
            play.row = 0;
            return;
        }
        int k = online.digit;
        if (new GArray { (int)Key.Left, (int)Key.A }.Contains(key) || (JoyButton)button == JoyButton.DpadLeft)
        {
            online.digit = Mathf.PosMod(k - 1, 4);
        }
        else if (new GArray { (int)Key.Right, (int)Key.D }.Contains(key) || (JoyButton)button == JoyButton.DpadRight)
        {
            online.digit = (k + 1) % 4;
        }
        else if (((Key)key >= Key.Key0 && (Key)key <= Key.Key9) || ((Key)key >= Key.Kp0 && (Key)key <= Key.Kp9))
        {
            online.digits = online.digits.Remove(k, 1).Insert(k, ((Key)key <= Key.Key9 ? (Key)key - Key.Key0 : (Key)key - Key.Kp0).ToString());
            online.digit = (k + 1) % 4;
        }
        else if (new GArray { (int)Key.Up, (int)Key.Down, (int)Key.W, (int)Key.S }.Contains(key) || new GArray { (int)JoyButton.DpadUp, (int)JoyButton.DpadDown }.Contains(button))
        {
            bool up = new GArray { (int)Key.Up, (int)Key.W }.Contains(key) || (JoyButton)button == JoyButton.DpadUp;
            online.digits = online.digits.Remove(k, 1).Insert(k, Mathf.PosMod(StringExtensions.ToInt(online.digits[k].ToString()) + (up ? 1 : -1), 10).ToString());
        }
    }

    public void online_choice(int row, int delta)
    {
        if (!online.active)
        {
            if (delta != 0)
            {
                return;
            }
            if (row == 0)
            {
                online.start();
            }
            else
            {
                online.entering = true;
                online.digit = 0;
                online.digits = "0000";
                online.status = "";
            }
            return;
        }
        if (online.live && row == 2 && ((RoomRide)g.session).rally.owner == ((RoomRide)g.session).room.you)
        {
            if (delta == 0)
            {
                ((RoomRide)g.session).rally.clear();
                play.row = 0;
                online.status = "Challenge closed. Free ride continues.";
            }
            return;
        }
        if (!online.live || row == online.labels().Count - 1)
        {
            if (delta == 0)
            {
                online.stop("Back in solo free ride");
                apply_light();
                quality();
                play.row = 0;
                g.controls.slots[0] = pad;
            }
            return;
        }
        if (row == 1 && delta != 0)
        {
            online.vehicle_key = Mathf.PosMod(online.vehicle_key + delta, Math.Max(1, ((RoomRide)g.session).peers.Count));
            return;
        }
        if (row == 1 && online.locked())
        {
            online.status = "Withdraw before fast travel";
        }
        else if (online.change(row, delta))
        {
            panel(0);
        }
    }
}
