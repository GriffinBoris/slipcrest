#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;
using System.Buffers.Binary;
using Slipcrest.Camera;
using Slipcrest.Network;
using Slipcrest.Rendering.Effects;
using Slipcrest.Rendering.Vehicles;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class FriendRide : RefCounted
{
    public FriendLink link = new FriendLink();
    public bool playing = false;
    public Machine remote;
    public GDict original = new GDict();
    public int next_send = 0;
    public int last_pose = 0;
    public byte[] shown = Array.Empty<byte>();
    public int next_swap = 0;
    public Vector2 origin = Vector2.Zero;
    public GArray controls = RideState.REST;
    public GArray commands = new GArray();
    public int serial = 0;
    public int notice = 0;
    public int message = 0;
    public Prediction prediction = new Prediction();
    public double last_impact = 0.0;
    public int last_send = -1000;
    public int last_reset = -1000;
    public int last_tow = -1000;

    public byte[] profile(RideGame g)
    {
        int model = g.selection[0].AsInt32();
        return (new GArray { model } + g.builds[0].AsGodotArray()[model].AsGodotArray() + g.trims[0].AsGodotArray()[model].AsGodotArray()).Select(item => item.As<byte>()).ToArray();
    }

    public virtual void press(RideGame g, string action)
    {
        FriendLobby lobby = g.lobby;
        if (action == "host")
        {
            if (lobby.addresses.Count == 0 || lobby.address_index >= lobby.addresses.Count)
            {
                return;
            }
            link = lobby.online() ? new RelayLink() : new FriendLink();
            if (link.host(lobby.addresses[lobby.address_index].AsString(), profile(g), link.Launch(g.site), g.weather))
            {
                lobby.code = link.invite;
                lobby.state = link.phase;
            }
            lobby.message = link.reason;
        }
        else if (action == "join")
        {
            link = lobby.online() ? new RelayLink() : new FriendLink();
            if (link.join(lobby.code, profile(g)))
            {
                lobby.state = link.phase;
            }
            lobby.message = link.reason;
        }
        else if (action == "cancel")
        {
            link.stop();
            g.mode = RideGame.Mode.GARAGE;
            g.cursor = g.rows().IndexOf("Ride with friend");
        }
        else if (action == "accept")
        {
            link.approve();
        }
        else if (action == "stop" || action == "decline")
        {
            link.stop();
            lobby.state = "choose";
            lobby.message = "";
            lobby.code = "";
        }
    }

    protected virtual int StartSite => Places.Get(link.world[4]).Id;

    public void begin(RideGame g)
    {
        // Start from a fresh instance of the same world. The session may never
        // write either player's garage settings, course records or offline ruts.
        g.save_stats();
        g.save_tracks();
        original = new GDict { ["sand"] = g.sand, ["selection"] = g.selection.Duplicate() };
        foreach (string key in new string[] { "site", "weather", "activity", "layout", "best", "best_run", "mileage" })
        {
            original[key] = g.Get(key);
        }
        playing = true;
        controls = RideState.REST;
        commands.Clear();
        serial = 0;
        notice = 0;
        message = 0;
        prediction = new Prediction();
        _guestTick = _receipt = 0;
        last_impact = 0.0;
        last_send = -1000;
        last_reset = -1000;
        last_tow = -1000;
        next_send = 0;
        last_pose = 0;
        g.site = StartSite;
        g.weather = link.world[5];
        g.activity = RideEvents.FREE;
        g.layout = 0;
        RideSand terrain = new_ground();
        terrain.authority = link.hosting;
        g.switch_world(terrain);
        g.controls.slots = new GArray { g.menu_pad, RideControls.NONE };
        origin = g.start_at(g.site);
        g.launch();
        spawn_riders(g);
    }

    public virtual RideSand new_ground()
    {
        return new RideSand();
    }

    public virtual void spawn_riders(RideGame g)
    {
        float yaw = Places.Get(g.site).Heading;
        float lane = link.hosting ? 2.2f : -2.2f;
        g.riders[0].As<Machine>().spawn(Places.Lane(origin, yaw, lane), yaw);
        shown = link.theirs;
        next_swap = 0;
        g.create_player(1, Places.Lane(origin, yaw, -lane), yaw, false, shown);
        remote = PopAt(g.riders, g.riders.Count - 1).As<Machine>();
        if (g.cameras.Count != 0)
        {
            g.cameras[0].As<ChaseCamera>().initialized = false;
        }
        if (!link.hosting) link.AcceptSnapshot = (kit, body) => AcceptSnapshot(g, kit, body);
        g.notify_user("Connected   /   " + RideGame.RIDES[remote.kind].AsString());
    }

    private bool AcceptSnapshot(RideGame g, byte[] kit, byte[] body)
    {
        if (body.Length < RideCodec.Header || !body.AsSpan(0, 10).SequenceEqual(link.mine) ||
            !prediction.timeline.Accepts(BinaryPrimitives.ReadUInt32LittleEndian(body.AsSpan(RideCodec.Clock)),
                BinaryPrimitives.ReadUInt32LittleEndian(body.AsSpan(RideCodec.Clock + 4)))) return false;
        var local = g.riders[0].As<Machine>();
        var host = kit.AsSpan().SequenceEqual(shown) ? remote : new Machine(g.sand, kit[0], ToValues(kit[1..6]));
        return RideCodec.ValidSnapshot(local.physics, host.physics, g.sand.soil, g.sand.soil,
            FriendPose.MAGIC, body, 1, RideState.MESSAGES.Count, Tow.MAX_FORCE);
    }

    public virtual void close(RideGame g)
    {
        link.AcceptSnapshot = null;
        link.stop();
        if (!playing)
        {
            return;
        }
        playing = false;
        remote = null;
        g.switch_world(original["sand"].As<Sand>());
        original.Remove("sand");
        foreach (Variant key in original.Keys)
        {
            g.Set(key.As<StringName>(), original[key]);
        }
        original.Clear();
    }

    public void tick(RideGame g) => tick(g, 1.0 / 60.0);
    public virtual void tick(RideGame g, double dt)
    {
        if (string.IsNullOrEmpty(link.phase))
        {
            return;
        }
        link.poll();
        if (string.IsNullOrEmpty(link.phase))
        {
            if (playing)
            {
                string reason = link.reason;
                g.garage();
                g.notify_user(reason);
            }
            else
            {
                g.lobby.message = link.reason;
                g.lobby.state = link.hosting ? "choose" : "entry";
            }
            return;
        }
        if (!playing)
        {
            if (link.phase != "riding")
            {
                g.lobby.state = link.phase;
                g.lobby.code = link.invite;
                if (link.phase == "approve" || (link.phase == "starting" && g.lobby.online()))
                {
                    g.lobby.message = link.address;
                }
                else
                {
                    g.lobby.message = "";
                }
                return;
            }
            begin(g);
        }
        long now = (long)Time.GetTicksMsec();
        bool idle = g.mode != RideGame.Mode.RIDE;
        if (link.hosting)
        {
            if (((RideSand)g.sand).overflow)
            {
                link.stop("Terrain connection fell behind. Create a new ride.");
            }
            else
            {
                link.soil.flush(link, (RideSand)g.sand, (int)now);
            }
        }
        else if (!link.soil.pump((RideSand)g.sand, dt))
        {
            link.stop("Terrain data interrupted. Create a new ride.");
        }
        if (string.IsNullOrEmpty(link.phase))
        {
            _lost(g);
            return;
        }
        if (!(link.frame.Length == 0))
        {
            if (!link.theirs.SequenceEqual(shown) && now >= next_swap)
            {
                g.tow.release();
                shown = link.theirs;
                next_swap = (int)(now + 1250);
                remote = g.replace_player(1, remote, shown);
                prediction.reset_body();
                last_pose = 0;
                g.notify_user("Rider switched to " + RideGame.RIDES[remote.kind].AsString());
            }
            if (link.theirs.SequenceEqual(shown))
            {
                if (link.hosting)
                {
                    _request(g, link.frame, (int)now);
                }
                else
                {
                    _snapshot(g, link.frame, (int)now);
                }
            }
            link.frame = Array.Empty<byte>();
        }
        if (now < next_send)
        {
            return;
        }
        // Reserve 32 packets/s for ordered soil, 26 for poses. Guest traffic
        // goes in the opposite direction. Rate limits include menu actions.
        if (link.socket == null && now - last_send < (link.hosting ? 38 : 18))
        {
            return;
        }
        if (link.hosting)
        {
            link.transmit(snapshot(g), idle);
        }
        else
        {
            int action = commands.Count != 0 ? commands[0].AsInt32() : 0;
            byte[] request = RideState.request(idle ? RideState.REST : controls, g.air_assist, action, serial + (action > 0 ? 1 : 0), link.soil);
            request = prediction.append_history(request);
            link.transmit(request, idle);
        }
        last_send = (int)now;
        next_send = (int)(now + (link.hosting ? 38 : 18));
        if (string.IsNullOrEmpty(link.phase))
        {
            _lost(g);
        }
    }

    public void _lost(RideGame g)
    {
        string reason = link.reason;
        g.garage();
        g.notify_user(reason);
    }

    public GArray pair(RideGame g)
    {
        return new GArray { g.riders[0].As<Machine>(), remote };
    }

    public virtual void command(RideGame g, string cmd)
    {
        if (cmd == "tow")
        {
            cmd = g.tow.attached ? "release" : "attach";
        }
        if (link.hosting)
        {
            _act(g, cmd, 0);
        }
        else if (commands.Count < 8 && RideState.ACTIONS.Contains(cmd))
        {
            commands.Add(RideState.ACTIONS.IndexOf(cmd));
        }
        next_send = 0;
    }

    public void announce(RideGame g, string text)
    {
        g.notify_user(text);
        message = Math.Max(0, RideState.MESSAGES.IndexOf(text));
        notice = (notice + 1) & 255;
        next_send = 0;
    }

    public void _act(RideGame g, string cmd, int slot)
    {
        GArray racers = pair(g);
        Machine m = racers[slot].As<Machine>();
        if (cmd == "attach" || cmd == "release")
        {
            if ((cmd == "attach") == g.tow.attached)
            {
                return;
            }
            if (cmd == "attach" && (link.paused || g.mode != RideGame.Mode.RIDE))
            {
                announce(g, "Wait for the other rider to resume");
                return;
            }
            announce(g, g.tow.toggle(racers, slot));
        }
        else if (cmd == "reset" && m.disabled > 0.0)
        {
            m.get_up();
        }
        else if (cmd == "reset" || cmd == "restart")
        {
            g.tow.release();
            if (cmd == "restart")
            {
                float yaw = Places.Get(g.site).Heading;
                m.spawn(Places.Lane(origin, yaw, slot == 0 ? 2.2f : -2.2f), yaw);
            }
            else
            {
                m.recover();
            }
            g.clear_fall(slot);
            if (g.cameras.Count != 0)
            {
                g.cameras[slot].As<ChaseCamera>().initialized = false;
            }
        }
        else if (cmd == "shift_up" || cmd == "shift_down")
        {
            m.shift(cmd == "shift_up" ? 1 : -1);
        }
    }

    private int _guestTick, _receipt;

    public byte[] snapshot(RideGame g)
    {
        int tick = ((RideSand)g.sand).ticks;
        var packet = RideState.snapshot(pair(g), g.tow, shown, serial, notice, message, prediction.ack, tick);
        // Echo the newest guest input tick plus our turnaround, modulo 65536.
        if (packet.Length != 0 && _guestTick != 0 && tick - _receipt < 60)
            BinaryPrimitives.WriteUInt16LittleEndian(packet.AsSpan(34), (ushort)(_guestTick + tick - _receipt));
        return packet;
    }

    public void _request(RideGame g, byte[] data, int now)
    {
        GArray parsed = RideState.controls(data);
        if (parsed.Count == 0)
        {
            return;
        }
        if (data.Length > 16)
        {
            _guestTick = (int)BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(16));
            _receipt = ((RideSand)g.sand).ticks;
        }
        prediction.receive(data);
        if (data.Length == 16)
        {
            controls = parsed;
            remote.air_assist = (data[5] & 2) != 0;
        }
        last_pose = now;
        link.soil.acknowledge((RideSand)g.sand, (int)BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(12)), data[7] != 0);
        if (data[6] == 0 || BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(8)) != serial + 1)
        {
            return;
        }
        string cmd = RideState.ACTIONS[data[6]].AsString();
        serial += 1;
        // A repeated input packet can only perform its one-shot action once.
        if (cmd is "reset" or "restart")
        {
            if (now - last_reset < 250)
            {
                return;
            }
            last_reset = now;
        }
        if (cmd is "attach" or "release")
        {
            if (now - last_tow < 100)
            {
                return;
            }
            last_tow = now;
        }
        _act(g, cmd, 1);
        next_send = 0;
    }

    public void _snapshot(RideGame g, byte[] data, int now)
    {
        // Ignore the old body while the host installs a requested swap.
        if (data.Length < RideCodec.Header || !data[0..10].SequenceEqual(link.mine))
        {
            return;
        }
        Machine m = g.riders[0].As<Machine>();
        Vector3 before = m.p;
        if (!prediction.reconcile(pair(g), g.tow, data, last_pose > 0 && now - last_pose < 250))
        {
            return;
        }
        if (commands.Count != 0 && BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(10)) == serial + 1)
        {
            PopAt(commands, 0).AsInt32();
            serial += 1;
            if (commands.Count != 0)
            {
                next_send = 0;
            }
        }
        if (notice != data[14])
        {
            notice = data[14];
            if (data[15] != 0)
            {
                g.notify_user(RideState.MESSAGES[data[15]].AsString());
            }
        }
        if (m.p.DistanceTo(before) > 8.0 && g.cameras.Count != 0)
        {
            g.cameras[0].As<ChaseCamera>().initialized = false;
        }
        last_pose = now;
    }

    public GArray partner_input()
    {
        bool idle = last_pose == 0 || link.paused || (long)Time.GetTicksMsec() - last_pose > 300;
        controls = prediction.consume(remote, controls, idle);
        if (idle)
        {
            return parked_input(remote);
        }
        return controls;
    }

    public GArray parked_input(Machine m)
    {
        return m.parked || m.v.Length() < .3 ? RideState.REST : new GArray { 0.0, 1.0, 0.0, 0.0, 0.0, false };
    }

    public virtual void render(RideGame g, double dt)
    {
        double distance = remote.p.DistanceTo(g.riders[0].As<Machine>().p);
        VehicleRig rig = g.rigs[1].As<VehicleRig>();
        rig.Visible = distance < 1200.0;
        if (rig.Visible)
        {
            rig.sync(dt);
            if (g.falls[1].As<Tumble>() != null)
            {
                g.falls[1].As<Tumble>().Pose(rig.stance);
            }
            rig.wear(remote.physics);
        }
        bool stopped = link.paused || (long)Time.GetTicksMsec() - last_pose > 400;
        if (stopped && !link.hosting)
        {
            foreach (Variant wheelValue in remote.wheels)
            {
                Tire wheel = wheelValue.As<Tire>();
                wheel.contact = false;
            }
        }
        if (distance < 180.0)
        {
            g.plumes[1].As<WheelSpray>().Sync(remote.physics, remote.sand.soil, remote.sand.revision, dt, true);
        }
        EngineSound motor = g.motors[1].As<EngineSound>();
        if (motor.players.Count == 0 && Engine.GetFramesDrawn() >= g.sound_start_frame)
        {
            motor.setup(remote.kind, -1);
        }
        motor.spatial(g.riders[0].As<Machine>(), remote, g.cameras[0].As<ChaseCamera>().Basis.X, dt);
        motor.mix_engine(remote, dt, g.audio_on && !stopped, .55 / (1.0 + distance * .09));
    }

    public virtual void hud(Node2D ui, Vector2 size)
    {
        Machine m = ui.Get("game").As<RideGame>().riders[0].As<Machine>();
        Vector3 delta = remote.p - m.p;
        int feet = (int)Math.Round((double)(delta.Length() * ui.Get("FEET").AsDouble()), MidpointRounding.AwayFromZero);
        string distance = feet < 5280 ? string.Format(CultureInfo.InvariantCulture, "{0} FT", feet) : string.Format(CultureInfo.InvariantCulture, "{0:F1} MI", feet / 5280.0);
        Vector3 dir = m.basis.Inverse() * delta;
        Vector2 bearing = new Vector2(-dir.X, -dir.Z).Normalized();
        string label = RideGame.RIDES[remote.kind].AsString().ToUpperInvariant() + "    /    " + distance;
        if (remote.bogged && !ui.Get("game").As<RideGame>().tow.attached)
        {
            label = "STUCK    /    " + distance;
        }
        if (link.paused)
        {
            label = "PAUSED    /    " + distance;
        }
        else if ((long)Time.GetTicksMsec() - last_pose > 1500)
        {
            label = "WAITING FOR RIDER";
        }
        double x = size.X - 200.0;
        ui.Call("slash", x - 168, 26, 336, 44, new Color("08111bca"));
        Vector2 p = new Vector2((float)(x - 137), 48);
        ui.Call("disc", p, 15.0, ui.Get("CYAN").AsColor());
        if (feet > 4)
        {
            Vector2 cross = bearing.Orthogonal() * 7.0f;
            ui.Call("solid", new Vector2[] { p + bearing * 11.0f, p - bearing * 7.0f + cross, p - bearing * 4.0f, p - bearing * 7.0f - cross }, ui.Get("INK").AsColor());
        }
        ui.Call("txt", new Vector2((float)(x + 12), 56), label, 21, ui.Get("CYAN").AsColor(), ui.Get("DISPLAY").As<Font>(), 1);
    }
}
