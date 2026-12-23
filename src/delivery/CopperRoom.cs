#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;
using System.Buffers.Binary;
using Slipcrest.Camera;
using Slipcrest.Delivery;
using Slipcrest.Gameplay;
using Slipcrest.Storage;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class CopperRoom : RefCounted
{
    // Generation 2 shares the contact-scale bed. Older clients would disagree on axle heights.
    public const int MAGIC = 0x435002;
    public static readonly GArray GROUPS = new GArray { "Rider tag", "Red Basin MX", "Stunt jam" };
    public static readonly GArray KINDS = new GArray { Rally.TAG, Rally.MOTO, Rally.STUNT };
    public RideGame game;
    public DeliveryRoute route;
    public Works works;
    public FieldGames play;
    public string status = "";
    public string digits = "0000";
    public int digit = 0;
    public bool entering = false;
    public int @event = 0;
    public bool live = false;
    public bool active = false;
    public GDict compatible = new GDict();
    public GDict syncs = new GDict();
    public bool entered = false;
    public bool pending_recovery = false;
    public int vehicle_key = 0;
    public int leader = 0;

    public void setup(RideGame g, FieldGames p, DeliveryRoute r, Works w)
    {
        game = g;
        play = p;
        route = r;
        works = w;
    }

    public bool start() => start("");
    public bool start(string code)
    {
        if (active)
        {
            return false;
        }
        if (code != "" && (code.Length != 4 || !code.IsValidInt() || new GArray { "+", "-" }.Contains(code[0].ToString())))
        {
            return false;
        }
        if (game.session.playing)
        {
            return false;
        }
        game.session = new RoomRide();
        FriendRide s = game.session;
        ((RoomRide)s).room.endpoint = game.room_endpoint;
        ((RoomRide)s).rally.copper = this;
        game.world_seed = 0;
        game.site = 0;
        game.lobby.code = code;
        route.tagging = false;
        active = true;
        live = false;
        entered = false;
        pending_recovery = false;
        leader = 0;
        compatible.Clear();
        syncs.Clear();
        status = code == "" ? "Creating a private ride…" : "Joining " + code + "…";
        game.lobby.message = "";
        s.press(game, code == "" ? "host" : "join");
        entering = false;
        return true;
    }

    public bool locked()
    {
        if (!live)
        {
            return false;
        }
        Rally race = ((RoomRide)game.session).rally;
        return race.playing && new GArray { Rally.OPEN, Rally.COUNT, Rally.LIVE }.Contains(race.phase);
    }

    public GArray labels()
    {
        if (!active)
        {
            return new GArray { "Create private ride", "Enter invite code" };
        }
        if (!live)
        {
            return new GArray { "Cancel connection" };
        }
        Rally r = ((RoomRide)game.session).rally;
        GArray rows = new GArray { r.owner != 0 ? r.action(((RoomRide)game.session).room.you) : "Open challenge", "Find a rider" };
        if (r.owner == ((RoomRide)game.session).room.you)
        {
            rows.Add("Close challenge");
        }
        rows.Add("Leave ride");
        return rows;
    }

    public void drive_to(int i)
    {
        FriendRide s = game.session;
        GArray others = new GArray(((RoomRide)s).peers.Keys);
        others.Sort();
        if (others.Count == 0)
        {
            status = "Waiting for another rider";
            return;
        }
        int id = others[Mathf.PosMod(i, others.Count)].AsInt32();
        Machine m = ((RoomRide)s).peers[id].As<RoomRider>().model;
        Vector3 point = m.p - m.basis.Z * 7.0f + m.basis.X * 4.0f;
        if (!game.inside_area(new Vector2(point.X, point.Z)))
        {
            return;
        }
        ((RoomRide)s).unhook(game);
        ((RoomRide)s).discontinuity(game);
        game.riders[0].As<Machine>().spawn(new Vector2(point.X, point.Z), Math.Atan2(m.basis.Z.X, m.basis.Z.Z));
        status = string.Format(CultureInfo.InvariantCulture, "Moved behind P{0}", 1 + ((RoomRide)s).room.seats[id].AsInt32());
    }

    public void stop() => stop("Ride closed");
    public void stop(string why)
    {
        if (!active)
        {
            return;
        }
        if (game.session is RoomRide)
        {
            game.session.close(game);
            game.session = new FriendRide();
        }
        status = why;
        active = false;
        live = false;
        entering = false;
        if (works != null)
        {
            works.tag_flags.Visible = false;
            works.ring.Visible = false;
        }
        if (entered)
        {
            game.launch();
            CopperRun.attach(route, game);
            route.reset();
            if (works != null)
            {
                works.sand = game.sand;
            }
            game.riders[0].As<Machine>().spawn(CopperRun.STARTS[0].AsVector2());
            game.controls.slots[0] = game.menu_pad;
            play.activity = -1;
            play.install();
        }
        entered = false;
    }

    public void tick(double dt)
    {
        if (!active)
        {
            return;
        }
        FriendRide s = game.session;
        s.tick(game, dt);
        if (game.session != s || string.IsNullOrEmpty(((RoomRide)s).room.phase))
        {
            string why = ((RoomRide)s).room.reason != "" ? ((RoomRide)s).room.reason : game.lobby.message;
            stop(why != "" ? why : "Disconnected");
            return;
        }
        if (!s.playing)
        {
            return;
        }
        if (((RoomRide)s).room.recovering)
        {
            status = "Reconnecting to " + ((RoomRide)s).room.invite;
            pending_recovery = true;
            return;
        }
        if (pending_recovery)
        {
            compatible.Clear();
            syncs.Clear();
            pending_recovery = false;
            leader = 0;
            status = "Reconnected";
        }
        if (!live)
        {
            entered = true;
            if (game.world_seed != 0 || game.site != 0 || game.weather > 1 || ((RoomRide)s).room.listed)
            {
                stop("Use a private race or tag code");
                return;
            }
            live = true;
            status = "Ride open";
            CopperRun.attach(route, game);
            route.reset();
            route.clean = false;
            if (works != null)
            {
                works.sand = game.sand;
                works.ring.Visible = false;
            }
            play.activity = -1;
            game.riders[0].As<Machine>().spawn(CopperRun.STARTS[0].AsVector2() + new Vector2((float)(((RoomRide)s).launch_offset.X * .71), (float)(((RoomRide)s).launch_offset.Y + 3.0)));
            play.install();
            game.controls.slots[0] = game.menu_pad;
        }
        foreach (Variant id in new GArray(compatible.Keys))
        {
            if (!((RoomRide)s).room.seats.ContainsKey(id))
            {
                compatible.Remove(id);
                syncs.Remove(id);
            }
        }
        route.outside = locked();
        int oldest = new GArray(((RoomRide)s).room.seats.Keys).Min().AsInt32();
        if (leader != oldest)
        {
            leader = oldest;
            route.follow_speed = -1.0;
        }
        if (works != null)
        {
            works.tag_flags.Visible = ((RoomRide)s).rally.owner != 0 && ((RoomRide)s).rally.kind == Rally.TAG;
        }
        if (game.status_time > 0.0)
        {
            status = game.status;
            game.status_time = Math.Max(0.0, game.status_time - dt);
        }
    }

    public bool change(int chosen, int delta)
    {
        FriendRide s = game.session;
        if (!live)
        {
            return false;
        }
        Rally r = ((RoomRide)s).rally;
        if (chosen == 1)
        {
            if (!locked())
            {
                drive_to(vehicle_key);
            }
            return !locked() && !(((RoomRide)s).peers.Count == 0);
        }
        if (chosen != 0)
        {
            return false;
        }
        if (r.owner == 0)
        {
            @event = Mathf.PosMod(@event + delta, GROUPS.Count);
            if (delta != 0)
            {
                return false;
            }
            r.kind = KINDS[@event].AsInt32();
            r.start = r.kind == Rally.MOTO ? BasinMx.START : BasinMx.TAG_CENTER;
            r.goal = r.kind == Rally.MOTO ? BasinMx.gate(1) : r.start;
            r.open(game);
        }
        else if (delta == 0)
        {
            r.press(game, "ok");
        }
        return delta == 0;
    }

    public void position(Rally r)
    {
        int seat = ((RoomRide)game.session).room.seats[((RoomRide)game.session).room.you].AsInt32();
        Vector2 p = BasinMx.grid(seat);
        double yaw = 0.0;
        if (r.kind == Rally.TAG)
        {
            double sector = Math.Tau * seat * .381966;
            Vector2 away = Vector2.FromAngle((float)sector);
            p = BasinMx.TAG_CENTER + away * 24.0f;
            yaw = Math.Atan2(-away.X, -away.Y);
        }
        ((RoomRide)game.session).unhook(game);
        ((RoomRide)game.session).epoch += 1;
        ((RoomRide)game.session).arrival = .7;
        game.clear_fall(0);
        game.riders[0].As<Machine>().spawn(p, yaw);
        if (game.cameras.Count != 0)
        {
            game.cameras[0].As<ChaseCamera>().initialized = false;
        }
        r.circuit.Reset(p);
        route.sprint = false;
        route.tagging = false;
        route.outside = true;
        play.activity = -1;
        play.style = new RaceRun();
    }

    public void write(byte[] data, Rally r)
    {
        RoomLink room = ((RoomRide)game.session).room;
        GArray v = play.builds[play.car].AsGodotArray();
        BinaryPrimitives.WriteUInt32LittleEndian(data.AsSpan(216), (uint)MAGIC);
        data[220] = (byte)(((RoomRide)game.session).epoch & 255);
        for (int i = 0; i < 9; i++)
        {
            data[221 + i] = (byte)v[i].AsInt32();
        }
        data[230] = (byte)route.stage;
        BinaryPrimitives.WriteSingleLittleEndian(data.AsSpan(231), (float)route.clock);
        BinaryPrimitives.WriteSingleLittleEndian(data.AsSpan(235), (float)route.truck_s);
        data[239] = (byte)r.circuit.passed;
        data[283] = (byte)((int)Math.Round((double)(Math.Clamp(route.truck_speed, 0.0, 10.0) * 20.0), MidpointRounding.AwayFromZero));
        if (r.owner != room.you || r.kind != Rally.TAG)
        {
            return;
        }
        int k = 0;
        foreach (Variant id in r.roster.Keys)
        {
            if (k >= 10)
            {
                break;
            }
            BinaryPrimitives.WriteUInt16LittleEndian(data.AsSpan(240 + k * 4), id.As<ushort>());
            BinaryPrimitives.WriteUInt16LittleEndian(data.AsSpan(242 + k * 4), (ushort)((int)Math.Round((double)(Math.Clamp(r.roster[id].AsDouble(), 0.0, 60.0) * 1000.0), MidpointRounding.AwayFromZero)));
            k += 1;
        }
        data[280] = (byte)k;
        BinaryPrimitives.WriteUInt16LittleEndian(data.AsSpan(281), (ushort)(int)Math.Round((double)(r.extra.grace * 1000.0), MidpointRounding.AwayFromZero));
    }

    public bool read(int id, byte[] data)
    {
        if (BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(216)) != MAGIC)
        {
            // A mismatched late join must never disconnect an existing group.
            RoomLink link = ((RoomRide)game.session).room;
            if (id < link.you && compatible.Count == 0)
            {
                link.stop("Different build. Choose Online races & tag.");
            }
            else
            {
                status = "One rider needs the same Slipcrest version";
            }
            return false;
        }
        GArray vals = ToValues(data[221..230]);
        vals.Add(0);
        if (!FieldGarage.Valid(vals) || data[239] > BasinMx.TOTAL)
        {
            return false;
        }
        RoomLink room = ((RoomRide)game.session).room;
        compatible[id] = true;
        syncs[id] = new GArray { data[220], vals, data[239] };
        // Service stop progress is monotonic during a room. A late joiner can
        // restore the pump from any peer, even if the original rider left.
        if (data[230] > route.stage && data[230] <= 3)
        {
            route.stage = data[230];
            if (route.mill_time < 0.0)
            {
                route.mill_time = route.clock;
            }
            route.progress = 0.0;
        }
        if (id == new GArray(room.seats.Keys).Min().AsInt32())
        {
            float distance = BinaryPrimitives.ReadSingleLittleEndian(data.AsSpan(235));
            float clock = BinaryPrimitives.ReadSingleLittleEndian(data.AsSpan(231));
            if (distance >= 0.0 && distance < route.main_length && clock >= 0.0 && clock < 1.0e7 && data[283] <= 200)
            {
                double diff = Mathf.Wrap(distance - route.truck_s, -route.main_length * .5, route.main_length * .5);
                bool snap = leader != id || route.follow_speed < 0.0 || Math.Abs(diff) > 30.0;
                leader = id;
                route.truck_s = Mathf.PosMod(route.truck_s + (snap ? diff : Math.Clamp(.23 * diff, -.66, .66)), route.main_length);
                route.follow_speed = data[283] * .05;
                if (snap)
                {
                    route.truck_speed = route.follow_speed;
                }
            }
        }
        return true;
    }

    public void scoreboard(Rally r, byte[] data)
    {
        if (data[280] > 10)
        {
            return;
        }
        RoomLink room = ((RoomRide)game.session).room;
        r.extra.grace = Math.Clamp(BinaryPrimitives.ReadUInt16LittleEndian(data.AsSpan(281)) * .001, 0.0, 2.7);
        for (int i = 0; i < data[280]; i++)
        {
            ushort id = BinaryPrimitives.ReadUInt16LittleEndian(data.AsSpan(240 + i * 4));
            if (!room.seats.ContainsKey(id))
            {
                continue;
            }
            double seconds = Math.Min(60.0, BinaryPrimitives.ReadUInt16LittleEndian(data.AsSpan(242 + i * 4)) * .001);
            if (id == room.you)
            {
                if (!r.playing)
                {
                    continue;
                }
                r.score = seconds;
            }
            r.roster[id] = seconds;
            r.run.Seen((int)id);
        }
    }

    public void score_tag(Rally r, double dt)
    {
        FriendRide s = game.session;
        Machine m = game.riders[0].As<Machine>();
        if (r.playing)
        {
            Vector2 @out = new Vector2(m.p.X, m.p.Z) - BasinMx.TAG_CENTER;
            if (@out.Length() > BasinMx.TAG_RADIUS)
            {
                Vector2 n = @out.Normalized();
                m.spawn(BasinMx.TAG_CENTER + n * (float)(BasinMx.TAG_RADIUS - 3.0), Math.Atan2(-n.X, -n.Y));
                ((RoomRide)s).epoch += 1;
                ((RoomRide)s).arrival = .36;
                game.notify_user("Outside the ring");
            }
        }
        if (r.owner != ((RoomRide)s).room.you)
        {
            return;
        }
        r.run.ScoreRing(((RoomRide)s).room.you, BasinMx.TAG_CENTER, BasinMx.TAG_RADIUS, dt);
    }
}
