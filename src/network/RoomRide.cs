#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;
using System.Buffers.Binary;
using Slipcrest.Network;
using static System.Buffers.Binary.BinaryPrimitives;
using Slipcrest.Camera;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Vehicles;
using Slipcrest.Simulation.Multiplayer;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class RoomRide : FriendRide
{
    public Rally rally = new Rally();
    public Node3D markers;
    public int marked_round = 0;
    public RoomCamp camp = new RoomCamp();
    public double worm_delay = 0.0;
    public bool sent_worm = false;
    public RoomLink room = new RoomLink();
    public GDict peers = new GDict();
    public RiderWorld riders = new RiderWorld();
    public RoomSand ground;
    public int epoch = 0;
    public int target = 0;
    public int partner = 0;
    public bool picking = false;
    public int watching = 0;
    public bool restoring = false;
    public bool warned_version = false;
    private byte[] _versions;
    private readonly HashSet<int> _incompatible = new();
    /// <summary>Whether it is known of everybody in the room where they are.</summary>
    internal bool Complete => peers.Count + _incompatible.Count + 1 >= room.seats.Count;
    public double arrival = 0.0;
    public Vector2 launch_offset = Vector2.Zero;

    public RoomRide()
    {
        link = room;
    }

    public override void press(RideGame g, string action)
    {
        if (action is "host" or "public" or "camp" or "join" or "browse")
        {
            camp = new RoomCamp();
            _departure = -1;
            _waitUntil = 0;
            _inspected = 0;
        }
        if (action == "camp")
        {
            byte[] world = RoomCamp.ReadWorld(g, out _departure, out camp.archive);
            if (!FriendLink.valid_world(world))
            {
                g.lobby.message = "Camp save unavailable";
                return;
            }
            camp.reopen = true;
            camp.profile = RoomCamp.location(g);
            room.connect_room(string.Format(CultureInfo.InvariantCulture, "RIDE {0} code {1}", RoomLink.GAME, Convert.ToHexStringLower(world)));
        }
        else if (action == "browse")
        {
            room.connect_room("FIND " + RoomLink.GAME);
        }
        else if (action is "host" or "public")
        {
            int selected = g.lobby.zone;
            if (RoomRide.UsesBeacon(selected)) _departure = selected;
            int zone = room.Launch(selected);
            if (!room.prepare_world(profile(g), zone, g.weather))
            {
                return;
            }
            string kind = action == "public" ? "public" : "code";
            room.connect_room(string.Format(CultureInfo.InvariantCulture, "RIDE {0} {1} {2}", RoomLink.GAME, kind, Convert.ToHexStringLower(room.world)));
        }
        else if (action == "join")
        {
            if (room.phase == "browse")
            {
                room.enter(g.lobby.code);
            }
            else
            {
                room.connect_room(string.Format(CultureInfo.InvariantCulture, "ENTER {0} {1}", RoomLink.GAME, g.lobby.code));
            }
        }
        else if (action == "stop")
        {
            room.stop();
            g.lobby.state = "choose";
            g.lobby.message = "";
            return;
        }
        else
        {
            base.press(g, action);
            return;
        }
        g.lobby.state = !string.IsNullOrEmpty(room.phase) ? room.phase : "choose";
        g.lobby.message = room.reason;
    }

    public override RideSand new_ground()
    {
        ground = new RoomSand();
        if (camp.reopen && !camp.restore(ground))
        {
            camp.reopen = false;
            room.stop("Camp save unreadable. Your offline tracks are safe.");
        }
        return ground;
    }

    public override void spawn_riders(RideGame g)
    {
        warned_version = false;
        _incompatible.Clear();
        _versions = room.revisions();
        ground.Rider = room.you;
        ground.Sync.Roster(room, ground.repair);
        ground.Sync.Step(ground, room.you);
        int seat = room.seats[room.you].AsInt32();
        launch_offset = new Vector2((float)((seat % 5 - 2) * 6.0), (float)(-(seat / 5) * 8.0));
        if (RoomRide.UsesBeacon(g.site))
        {
            float angle = Places.Get(g.site).Heading;
            launch_offset = Grid(seat, angle);
            if (FindLanding(g, origin, angle, out var spot)) launch_offset = spot - origin;
        }
        if (camp.reopen && g.inside_area(camp.anchor))
        {
            g.riders[0].As<Machine>().spawn(camp.anchor, camp.heading, camp.height);
        }
        else
        {
            g.riders[0].As<Machine>().spawn(origin + launch_offset, Places.Get(g.site).Heading);
        }
        room.mine = profile(g);
        if (g.cameras.Count != 0)
        {
            g.cameras[0].As<ChaseCamera>().initialized = false;
        }
        if (!g.hud) g.notify_user($"{room.title}    /    Code  {room.invite}");
    }

    public void unhook(RideGame g)
    {
        if (partner != 0 || g.tow.attached)
        {
            room.send_text("DROP");
        }
        g.tow.release();
        partner = 0;
        remote = null;
    }

    public override void close(RideGame g)
    {
        foreach (Variant riderValue in new GArray(peers.Values))
        {
            RoomRider rider = riderValue.As<RoomRider>();
            rider.clear();
        }
        peers.Clear();
        riders.Clear();
        if (markers != null)
        {
            markers.Free();
            markers = null;
        }
        marked_round = 0;
        rally.clear();
        picking = false;
        partner = 0;
        base.close(g);
        ground = null;
    }

    public override void tick(RideGame g, double _dt)
    {
        room.poll();
        if (room.recovering && !restoring)
        {
            restoring = true;
            if (ground != null)
            {
                ground.clear_remote();
            }
            g.tow.release();
            partner = 0;
            remote = null;
            watching = 0;
            picking = false;
            foreach (Variant peerValue in new GArray(peers.Values))
            {
                RoomRider peer = peerValue.As<RoomRider>();
                peer.clear();
            }
            peers.Clear();
            riders.Clear();
            _incompatible.Clear();
            camp.outgoing.Clear();
            camp.delivered.Clear();
            rally.extra.pins.Clear();
            rally.extra.names.Clear();
            rally.liveries.Clear();
            rally.clear();
            g.notify_user("Connection lost   /   Rejoining " + room.invite);
        }
        if (room.rejoined)
        {
            restoring = false;
            room.rejoined = false;
            camp.reopen = false;
            ground?.repair.Advance(room.you, ground.ticks);
            arrival = 1.0;
            epoch += 1;
            g.notify_user("Reconnected   /   " + room.title);
        }
        if (string.IsNullOrEmpty(room.phase))
        {
            if (playing)
            {
                string why = room.reason;
                g.garage();
                g.notify_user(why);
            }
            else if (g.lobby.state != "choose" && !string.IsNullOrEmpty(room.reason))
            {
                g.lobby.message = room.reason;
                g.lobby.state = "choose";
                room.reason = "";
            }
            return;
        }
        if (room.phase == "browse")
        {
            g.lobby.refresh(room.directory, room.arrived);
            return;
        }
        if (room.phase != "riding")
        {
            return;
        }
        if (!playing)
        {
            if (WaitingForStart()) return;
            begin(g);
        }
        if (ground != null)
        {
            ground.Rider = room.you;
            ground.Sync.Roster(room, ground.repair);
        }
        _incompatible.RemoveWhere(id => !room.seats.ContainsKey(id));
        Prune(rally.liveries);
        Prune(rally.extra.names);
        Prune(rally.extra.pins);
        foreach (Variant id in new GArray(peers.Keys))
        {
            if (!room.seats.ContainsKey(id))
            {
                if (partner == id.AsInt32())
                {
                    g.tow.release();
                    remote = null;
                    partner = 0;
                }
                peers[id].As<RoomRider>().clear();
                peers.Remove(id);
                riders.Remove(id.AsInt32());
                if (watching == id.AsInt32())
                {
                    watching = 0;
                    if (g.cameras.Count != 0)
                    {
                        g.cameras[0].As<ChaseCamera>().initialized = false;
                    }
                }
                camp.forget(id.AsInt32());
                g.notify_user(string.Format(CultureInfo.InvariantCulture, "Rider left    /    {0} online", room.seats.Count));
            }
        }
        foreach (Variant packet in room.incoming)
        {
            if (packet.VariantType == Variant.Type.Vector2I)
            {
                _strap(g, packet.AsVector2I());
            }
            else
            {
                _frame(g, packet.AsByteArray());
            }
        }
        room.incoming.Clear();
        // Never silently change a teleport target when someone disconnects.
        if (target != 0 && !peers.ContainsKey(target))
        {
            target = 0;
        }
    }

    public byte[] frame(Machine m)
    {
        var pose = FriendPose.encode(m);
        if (pose.Length == 0) return [];
        PoseCodec.Wear(m.physics, pose, ground.ticks / 4);
        Span<byte> sync = stackalloc byte[RoomRepair.Budget];
        sync[..RoomRepair.Header].Clear();
        _versions ??= room.revisions();
        _versions.CopyTo(sync);
        WriteUInt16LittleEndian(sync[26..], (ushort)watching);
        int crash = m.disabled > 0 ? 14 : 0;
        int used = ground.Sync.Encode(ground, room.you, m.p, sync[..(sync.Length - crash)]);
        if (crash != 0)
        {
            var body = m.physics;
            for (int i = 0; i < 3; ++i)
            {
                WriteHalfLittleEndian(sync[(used + i * 2)..], (Half)body.CrashVelocity[i]);
                WriteHalfLittleEndian(sync[(used + 6 + i * 2)..], (Half)body.CrashSpin[i]);
            }
            WriteHalfLittleEndian(sync[(used + 12)..], (Half)body.CrashYaw);
        }
        return ground.contacts.Packet(room.mine, pose, epoch, m.disabled, sync[..(used + crash)]);
    }

    private void Prune(GDict values)
    {
        foreach (Variant id in values.Keys)
            if (!room.seats.ContainsKey(id)) values.Remove(id);
    }

    private void Mismatch(RideGame g, int id)
    {
        if (id == 0) return;
        _incompatible.Add(id);
        if (warned_version) return;
        warned_version = true;
        g.notify_user(FriendLink.Incompatible);
    }

    public void _frame(RideGame g, byte[] data)
    {
        if (data.Length is < 318 or > 942) return;
        ushort id = BinaryPrimitives.ReadUInt16LittleEndian(data.AsSpan(0));
        if (id == room.you || (id != 0 && !room.seats.ContainsKey(id)))
        {
            return;
        }
        if ((data.Length == Rally.SIZE + 2 || data.Length == RoomCamp.SIZE + 2) && BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(2)) == Rally.MAGIC)
        {
            if (data.Length == RoomCamp.SIZE + 2 && ReadUInt32LittleEndian(data.AsSpan(6)) != room.Signature())
            {
                Mismatch(g, id);
                return;
            }
            // Only a validated live pose establishes compatibility. Looking
            // up the starting grid before spawn does not admit gameplay.
            if (!peers.ContainsKey(id) || _incompatible.Contains(id)) return;
            rally.receive(g, id, data[2..(Rally.SIZE + 2)]);
            if (data.Length == RoomCamp.SIZE + 2) camp.receive(g, id, data[2..]);
            return;
        }
        if (data.Length >= 6 && Sandworm.IsFrame(data.Length - 2, BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(2))))
        {
            if (id != 0 && peers.ContainsKey(id) && !_incompatible.Contains(id))
            {
                RoomRider owner = peers[id].As<RoomRider>();
                owner.worm = Sandworm.Decode(data[2..], owner.model.p);
                owner.worm_seen = (int)(long)Time.GetTicksMsec();
            }
            return;
        }
        byte[] build = data[2..12];
        if (!FriendLink.valid_ride(build))
        {
            return;
        }
        int end = build[0] == 0 ? 318 : 462;
        if (data.Length < end || (data.Length - end) % SweepStream.Stride != 0)
        {
            return;
        }
        // A historical frame has no rider and bypasses Pose.apply. Never replay
        // its tire strokes through a different version of the sand solver.
        uint header = BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(18));
        int start = data.Length - (data[14] + data[15] + data[16] + data[17]) * SweepStream.Stride;
        if (header != (FriendPose.MAGIC | build[0]) || start < end + RoomRepair.Header ||
            !data.AsSpan(end, 8).SequenceEqual(_versions))
        {
            Mismatch(g, id);
            return;
        }
        var sync = data.AsSpan(end, start - end);
        int used = RoomRepair.Length(sync);
        if (sync.Length > RoomRepair.Budget || used + (data[13] == 0 ? 0 : 14) > sync.Length) return;
        Vector3 velocity = default, spin = default;
        float yaw = 0;
        if (data[13] != 0)
        {
            for (int i = 0; i < 3; ++i)
            {
                velocity[i] = (float)ReadHalfLittleEndian(sync[(used + i * 2)..]);
                spin[i] = (float)ReadHalfLittleEndian(sync[(used + 6 + i * 2)..]);
            }
            yaw = (float)ReadHalfLittleEndian(sync[(used + 12)..]);
            if (!(velocity.Length() <= 200 && spin.Length() <= 150 && Math.Abs(yaw) <= 3.15)) return;
        }
        if (id == 0)
        {
            Vector3 center = new Vector3(BinaryPrimitives.ReadSingleLittleEndian(data.AsSpan(26)), 0.0f, BinaryPrimitives.ReadSingleLittleEndian(data.AsSpan(34)));
            if (center.IsFinite() && center.Length() < SweepStream.Limit)
            {
                ground.receive(data, start, center);
            }
            return;
        }
        uint tick = ReadUInt32LittleEndian(sync[8..]);
        if (tick > int.MaxValue || ReadUInt32LittleEndian(sync[12..]) > int.MaxValue ||
            ReadUInt32LittleEndian(sync[20..]) > int.MaxValue) return;
        if (!ground.Sync.Fresh(id, tick))
        {
            // A late frame can still answer a repair request. Its pose and
            // contact sweeps have already been superseded.
            ground.Sync.Receive(ground, room.you, id, sync, default, focus(g).p);
            return;
        }
        RoomRider rider = peers.GetValueOrDefault(id).As<RoomRider>();
        long now = (long)Time.GetTicksMsec();
        bool replace = rider == null || !build.SequenceEqual(rider.build);
        Machine machine = default;
        // Rebuild a rig at most once a second, however fast a friend flips
        // through the workshop. Still process valid tire strokes in order.
        if (replace && rider != null && now - rider.changed < 1000)
        {
            if (data.Length > start)
            {
                Machine probe = rider.model;
                if (probe.kind != build[0])
                {
                    probe = new Machine(ground, build[0], ToValues(build[1..6]));
                }
                if (FriendPose.apply(probe, data[18..end], 1.0, true))
                {
                    Vector3 center = new(ReadSingleLittleEndian(data.AsSpan(26)), 0, ReadSingleLittleEndian(data.AsSpan(34)));
                    ground.Sync.Receive(ground, room.you, id, sync, center, focus(g).p);
                    ground.receive(data, start, center);
                }
            }
            return;
        }
        if (replace)
        {
            machine = new Machine(ground, build[0], ToValues(build[1..6]));
            machine.manual = build[6] != 0;
        }
        else
        {
            machine = rider.model;
        }
        Vector3 old = machine.p;
        Basis old_basis = machine.basis;
        if (!FriendPose.apply(machine, data[18..end], 1.0))
        {
            return;
        }
        _incompatible.Remove(id);
        ground.Sync.Receive(ground, room.you, id, sync, machine.p, focus(g).p);
        ground.receive(data, start, machine.p);
        if (replace)
        {
            if (rider != null)
            {
                if (partner == id)
                {
                    unhook(g);
                }
                rider.clear();
            }
            else
            {
                g.notify_user(string.Format(CultureInfo.InvariantCulture, "Rider {0:D2} joined", room.seats[id].AsInt32() + 1));
            }
            rider = new RoomRider();
            rider.number = (int)id;
            rider.build = build;
            rider.model = machine;
            rider.changed = (int)now;
            peers[id] = rider;
        }
        machine.physics.CrashVelocity = velocity;
        machine.physics.CrashSpin = spin;
        machine.physics.CrashYaw = yaw;
        machine.disabled = Math.Min(6.0, data[13] / 30.0);
        // Terrain strokes stay at their original world coordinates. Only the
        // visual nozzle follows the smoothed hub between incoming poses.
        if (rider.anchors.Length != machine.wheels.Count)
        {
            Array.Resize(ref rider.anchors, machine.wheels.Count);
        }
        for (int i = 0; i < machine.wheels.Count; i++)
        {
            Tire wheel = machine.wheels[i].As<Tire>();
            if (wheel.contact)
            {
                rider.anchors[i] = (wheel.hit - machine.p) * machine.basis;
            }
        }
        bool continuous = rider.epoch == data[12] && old.DistanceTo(machine.p) < 8.0;
        riders.Receive((int)id, now, new Transform3D(machine.basis, machine.p), continuous);
        if (continuous)
        {
            machine.p = old;
            machine.basis = old_basis;
        }
        else if (partner == id)
        {
            unhook(g);
        }
        rider.epoch = data[12];
        rider.seen = (int)now;
    }

    public void step_peers(RideGame g, double dt)
    {
        long now = (long)Time.GetTicksMsec();
        Machine local = g.riders[0].As<Machine>();
        rally.step(g, dt);
        ground.peer_count = peers.Count;
        ground.drain_contacts(local.p);
        arrival = Math.Max(0.0, arrival - dt);
        GArray active = new GArray(peers.Values);
        foreach (Variant riderValue in active)
        {
            RoomRider rider = riderValue.As<RoomRider>();
            Machine m = rider.model;
            riders.Sync(rider.number, new Transform3D(m.basis, m.p), m.v, m.spin, !m.grounded && m.disabled <= 0.0);
        }
        riders.Step(now, dt);
        foreach (Variant riderValue in active)
        {
            RoomRider rider = riderValue.As<RoomRider>();
            Machine m = rider.model;
            double age = (now - rider.seen) * .001;
            Transform3D pose = riders.Pose(rider.number, new Transform3D(m.basis, m.p));
            m.p = pose.Origin;
            m.basis = pose.Basis;
            for (int i = 0; i < rider.anchors.Length; i++)
            {
                Tire wheel = m.wheels[i].As<Tire>();
                if (wheel.contact)
                {
                    wheel.hit = m.p + m.basis * rider.anchors[i];
                }
            }
            rider.StepFall(dt);
            if (arrival <= 0.0 && age < .22 && !rally.held())
            {
                local.collide(m);
            }
        }
        if (partner != 0 && !g.tow.attached)
        {
            unhook(g);
        }
    }

    public void freeze_motors(bool paused)
    {
        foreach (Variant riderValue in new GArray(peers.Values))
        {
            RoomRider rider = riderValue.As<RoomRider>();
            if (rider.motor != null)
            {
                rider.motor.set_frozen(paused);
            }
        }
    }

    public void finish(RideGame g)
    {
        Machine m = g.riders[0].As<Machine>();
        ground.settle(RideSand.DT);
        ground.wind_near(g.riders);
        if (ground.collect())
        {
            byte[] data = frame(m);
            if (data.Length != 0) room.send_frame(data);
        }
        // The relay allows 40 packets/sec. Leave the 30 Hz vehicle stream intact.
        worm_delay -= RideSand.DT;
        if (g.hunt.hunters.Count != 0 && g.mode == RideGame.Mode.RIDE && g.hunt.hunters[0].As<Sandworm>().Age >= Sandworm.TrackingTime())
        {
            if (worm_delay <= 0.0)
            {
                room.send_frame(g.hunt.hunters[0].As<Sandworm>().Encode());
                worm_delay = .25;
                sent_worm = true;
            }
        }
        else if (sent_worm)
        {
            stop_worm();
        }
    }

    public void stop_worm()
    {
        if (sent_worm)
        {
            room.send_frame(new Sandworm().Encode());
        }
        sent_worm = false;
    }

    public void append_worms(RideGame g, GArray poses)
    {
        long now = (long)Time.GetTicksMsec();
        Vector3 at = focus(g).p;
        GArray nearby = new GArray();
        foreach (Variant riderValue in new GArray(peers.Values))
        {
            RoomRider rider = riderValue.As<RoomRider>();
            double elapsed = (now - rider.worm_seen) * .001;
            if (rider.worm.Count == 0 || elapsed > .85 || at.DistanceSquaredTo(rider.worm[2].AsVector3()) > 320.0 * 320.0)
            {
                continue;
            }
            GArray pose = rider.worm.Duplicate();
            pose[0] = pose[0].AsDouble() + elapsed;
            if (pose[0].AsDouble() <= Sandworm.EndTime())
            {
                nearby.Add(pose);
            }
        }
        SortBy<GArray>(nearby, (a, b) => { return at.DistanceSquaredTo(a[2].AsVector3()) < at.DistanceSquaredTo(b[2].AsVector3()); });
        poses.AddRange(nearby.GetSliceRange(0, 2));
    }

    // Reuse the race pylons without touching local event progress or records.
    public void _course(RideGame g)
    {
        int token = rally.owner != 0 && rally.kind != Rally.JUMP ? rally.serial : 0;
        if (marked_round == token)
        {
            return;
        }
        marked_round = token;
        if (markers != null)
        {
            markers.Free();
            markers = null;
        }
        if (token == 0)
        {
            return;
        }
        RideEvents flags = new RideEvents();
        markers = flags;
        g.desert.AddChild(flags);
        flags.origin = rally.start;
        if (rally.kind == Rally.COURSE)
        {
            foreach (Vector2 gate in rally.extra.flags)
            {
                Append(ref flags.course, gate);
            }
        }
        Append(ref flags.course, rally.goal);
        if (rally.race())
        {
            flags.width = rally.kind == Rally.COURSE ? 13.0 : 37.0;
            for (int i = 0; i < flags.course.Length; i++)
            {
                flags.add_gate(i, g.sand, i == flags.course.Length - 1);
            }
        }
        else
        {
            flags.width = 13.0;
            for (int j = 0; j < 4; j++)
            {
                flags.origin = rally.goal + Vector2.FromAngle((float)(j * Math.PI / 4.0));
                flags.add_gate(0, g.sand, false);
            }
        }
    }

    public override void render(RideGame g, double dt)
    {
        _course(g);
        Vector3 at = focus(g).p;
        GArray near = new GArray(peers.Values);
        SortBy<RoomRider>(near, (a, b) => { return a.model.p.DistanceSquaredTo(at) < b.model.p.DistanceSquaredTo(at); });
        bool created = false;
        for (int i = 0; i < near.Count; i++)
        {
            RoomRider rider = near[i].As<RoomRider>();
            float distance = rider.model.p.DistanceTo(at);
            if (rider.rig == null)
            {
                if (distance > 1100.0 || created)
                {
                    continue;
                }
                created = true;
            }
            rider.present(g, dt, distance, i < 2 && distance < 90.0, i);
            int style = rally.liveries.GetValueOrDefault(rider.number, 0).AsInt32();
            if (rider.rig != null && rider.graphics != style)
            {
                rider.graphics = style;
                rider.rig.graphics(style);
            }
        }
    }

    public void _strap(RideGame g, Vector2I ends)
    {
        if (ends.Y == 0)
        {
            if (ends.X == room.you || ends.X == partner)
            {
                g.tow.release();
                partner = 0;
                remote = null;
            }
            return;
        }
        if (!new GArray { ends.X, ends.Y }.Contains(room.you))
        {
            return;
        }
        int id = ends.X == room.you ? ends.Y : ends.X;
        if (!peers.ContainsKey(id))
        {
            room.send_text("DROP");
            return;
        }
        remote = peers[id].As<RoomRider>().model;
        partner = id;
        if (!g.tow.attached)
        {
            string msg = g.tow.toggle(pair(g), 0);
            if (!g.tow.attached)
            {
                unhook(g);
            }
            g.notify_user(msg);
        }
    }

    public override void command(RideGame g, string cmd)
    {
        Machine m = g.riders[0].As<Machine>();
        if (cmd == "shift_up" || cmd == "shift_down")
        {
            m.shift(cmd == "shift_up" ? 1 : -1);
        }
        else if (cmd == "reset" && m.disabled > 0.0)
        {
            m.get_up();
        }
        else if (cmd == "restart" || cmd == "reset")
        {
            unhook(g);
            if (cmd == "restart")
            {
                m.spawn(origin + launch_offset, Places.Get(g.site).Heading);
            }
            else
            {
                m.recover();
            }
            discontinuity(g);
        }
        else if (cmd == "tow")
        {
            if (partner != 0)
            {
                unhook(g);
                g.notify_user("Tow strap released");
                return;
            }
            double best = double.PositiveInfinity;
            int id = 0;
            foreach (Variant key in peers.Keys)
            {
                float distance = m.p.DistanceTo(peers[key].As<RoomRider>().model.p);
                if (distance < best)
                {
                    best = distance;
                    id = key.AsInt32();
                }
            }
            if (id == 0 || best > Tow.MAX_DISTANCE)
            {
                g.notify_user("Move within 30 ft of a rider");
                return;
            }
            string msg = g.tow.toggle(new GArray { m, peers[id].As<RoomRider>().model }, 0);
            if (g.tow.attached)
            {
                g.tow.release();
                room.send_text("TOW " + id.ToString());
            }
            else
            {
                g.notify_user(msg);
            }
        }
    }

    public void discontinuity(RideGame g)
    {
        rally.interrupted(g);
        Relocated(g);
    }

    private void Relocated(RideGame g)
    {
        g.hunt.reset(0);
        g.atlas.CancelTrail(0);
        epoch += 1;
        arrival = .65;
        g.clear_fall(0);
        if (g.cameras.Count != 0)
        {
            g.cameras[0].As<ChaseCamera>().initialized = false;
        }
    }

    public Machine focus(RideGame g)
    {
        return watching != 0 && peers.ContainsKey(watching) ? peers[watching].As<RoomRider>().model : g.riders[0].As<Machine>();
    }

    public void pick(RideGame g, string cmd)
    {
        GArray ids = new GArray(peers.Keys);
        ids.Sort();
        if (cmd is "pause" or "back")
        {
            picking = false;
        }
        else if (ids.Count != 0 && (cmd is "up" or "down"))
        {
            if (target == 0)
            {
                target = cmd == "down" ? ids[0].AsInt32() : ids[ids.Count - 1].AsInt32();
            }
            else
            {
                target = ids[Mathf.PosMod(ids.IndexOf(target) + (cmd == "down" ? 1 : -1), ids.Count)].AsInt32();
            }
        }
        else if (cmd == "cam" && target != 0 && peers.ContainsKey(target))
        {
            if (rally.playing || partner != 0)
            {
                g.notify_user("Leave the challenge or tow to spectate");
                return;
            }
            watching = target;
            picking = false;
            if (g.cameras.Count != 0)
            {
                g.cameras[0].As<ChaseCamera>().initialized = false;
            }
            g.resume();
        }
        else if (cmd == "ok" && target != 0 && peers.ContainsKey(target))
        {
            teleport(g, target);
        }
    }

    public bool teleport(RideGame g, int id)
    {
        if (!peers.ContainsKey(id) || (long)Time.GetTicksMsec() - peers[id].As<RoomRider>().seen > 1400)
        {
            g.notify_user("Waiting for a rider position");
            return false;
        }
        Machine other = peers[id].As<RoomRider>().model;
        double yaw = Math.Atan2(other.basis.Z.X, other.basis.Z.Z);
        // Who rides through a tunnel is joined there and not on the hill above.
        double floor = ground.soil.Height(other.p.X, other.p.Z) > other.p.Y + 2 ? other.p.Y : double.PositiveInfinity;
        for (int i = 0; i < 24; i++)
        {
            double angle = yaw + (i % 8) * Math.PI * .25;
            Vector2 p = new Vector2(other.p.X, other.p.Z) - new Vector2((float)Math.Sin(angle), (float)Math.Cos(angle)) * (float)(8.0 + 5.0 * (i / 8));
            if (ClearLanding(g, p, floor))
            {
                unhook(g);
                g.riders[0].As<Machine>().spawn(p, yaw, floor);
                discontinuity(g);
                picking = false;
                g.resume();
                return true;
            }
        }
        g.notify_user("No clear ground nearby. Try again.");
        return false;
    }

    public override void hud(Node2D ui, Vector2 size)
    {
        if (watching != 0)
        {
            ui.Call("txt", new Vector2((float)(size.X * .5), (float)(size.Y - 63.0)), "WATCHING   /   " + rally.extra.name_for(room, watching) + "      •      PAUSE TO RETURN", 28, ui.Get("YELLOW").AsColor(), ui.Get("DISPLAY").As<Font>(), 1, 4);
        }
        rally.draw(ui, size);
        ui.Call("room_plate", size, room);
        ChaseCamera camera = ui.Get("game").As<RideGame>().cameras[0].As<ChaseCamera>();
        // Keep rider labels clear of objectives and the standings, even in a full room.
        GArray occupied = new GArray();
        if (rally.owner != 0)
        {
            int rows = rally.phase == Rally.RESULTS ? rally.roster.Count : Math.Min(3, rally.roster.Count);
            occupied.Add(new Rect2(size.X - 345, 88, 345, 110 + 30 * rows));
            occupied.Add(new Rect2((float)(size.X * .5 - 268), 80, 536, 190));
        }
        foreach (Variant id in peers.Keys)
        {
            Machine m = peers[id].As<RoomRider>().model;
            Vector3 point = m.p + Vector3.Up * 2.2f;
            if (!camera.IsPositionInFrustum(point) || point.DistanceTo(camera.GlobalPosition) > 190.0)
            {
                continue;
            }
            Vector2 at = camera.UnprojectPosition(point) * size / camera.GetViewport().GetVisibleRect().Size;
            Rect2 rect = new Rect2(at - new Vector2(61.0f, 15.0f), new Vector2(122.0f, 30.0f));
            if (at.Y < 190.0 || at.Y > size.Y - 205.0 || at.X < 64.0 || at.X > size.X - 64.0)
            {
                continue;
            }
            if (occupied.Any(item => new Func<Rect2, bool>((r) => { return rect.Intersects(r); })(item.As<Rect2>())))
            {
                continue;
            }
            occupied.Add(rect);
            ui.Call("box", rect.Position.X, rect.Position.Y, 122.0, 30.0, new Color("0b121bd4"));
            string name = rally.extra.name_for(room, id.AsInt32());
            ui.Call("txt", at + new Vector2(0.0f, 8.0f), name, ui.Call("fit", name, ui.Get("DISPLAY").As<Font>(), 19, 114.0).AsInt32(), ui.Get("CYAN").AsColor(), ui.Get("DISPLAY").As<Font>(), 1);
        }
    }
}
