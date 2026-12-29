#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;
using System.Buffers.Binary;
using Slipcrest.Camera;
using Slipcrest.Gameplay;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class Rally : RefCounted
{
    public const int CLIMB = 0;
    public const int DRAG = 1;
    public const int JUMP = 2;
    public const int CROWN = 3;
    public const int RESCUE = 4;
    public const int TAG = 5;
    public const int INFECTION = 6;
    public const int CONVOY = 7;
    public const int STUNT = 8;
    public const int COURSE = 9;
    public const int MOTO = 10;
    public const int HERON = 11;
    public const int FREE = 0;
    public const int OPEN = 1;
    public const int COUNT = 2;
    public const int LIVE = 3;
    public const int RESULTS = 4;
    // Opt-in room events. The marker owner announces the course and the
    // countdown. Every rider clocks their own run at physics rate. Scores are
    // for friendly competition only and cannot grant credits or edit saves.
    public const int MAGIC = 0x314353fe;
    public const int SIZE = 316;
    public const int CampCodec = RoomCamp.CODEC;
    public const double RATE = .235;
    public static readonly GArray TYPES = new GArray
    {
        "Hill climb",
        "Drag race",
        "Long jump",
        "King of the hill",
        "Tow rescue",
        "Tag",
        "Infection",
        "Convoy",
        "Stunt jam",
        "Gate race",
        "Red Basin MX",
        "Heron Fork"
    };
    public CopperRoom copper;
    public RoomPlay extra = new RoomPlay();
    public ChallengeSession run;
    public BasinCircuit circuit;
    public int kind
    {
        get => run.Kind;
        set => run.Kind = value;
    }
    public int phase
    {
        get => run.Phase;
        set => run.Phase = value;
    }
    public int owner
    {
        get => run.Owner;
        set => run.Owner = value;
    }
    public int serial
    {
        get => (int)run.Serial;
        set => run.Serial = value;
    }
    public Vector2 start
    {
        get => run.Start;
        set => run.Start = value;
    }
    public Vector2 goal
    {
        get => run.Goal;
        set => run.Goal = value;
    }
    public bool marking
    {
        get => run.Marking;
        set => run.Marking = value;
    }
    public bool playing
    {
        get => run.Playing;
        set => run.Playing = value;
    }
    public double delay = 0.0;
    public double elapsed
    {
        get => run.Elapsed;
        set => run.Elapsed = value;
    }
    public double score
    {
        get => run.Score;
        set => run.Score = value;
    }
    public GDict trap;
    public GDict roster;
    public bool offset_ready = false;
    public GDict liveries = new GDict();

    public Rally()
    {
        run = extra.run;
        circuit = run.Circuit;
        trap = run.Trap;
        roster = run.Roster;
    }

    public string action(int me)
    {
        if (marking)
        {
            return "Set finish";
        }
        if (owner == 0)
        {
            return "Challenge";
        }
        if (owner == me)
        {
            return new GArray { "", "Start challenge", "Cancel challenge", "End challenge", "Rematch" }[phase].AsString();
        }
        if (phase == OPEN && !playing)
        {
            return "Join challenge";
        }
        if (playing && phase != RESULTS)
        {
            return "Withdraw";
        }
        return "View standings";
    }

    public string status(int me)
    {
        if (owner == 0)
        {
            return !marking ? TYPES[kind].AsString() : "";
        }
        if (owner == me && phase == OPEN)
        {
            return string.Format(CultureInfo.InvariantCulture, "{0} ready", roster.Count);
        }
        return TYPES[kind].AsString();
    }

    public string hint(int me)
    {
        if (marking && kind == COURSE)
        {
            return "Use Place gate along your line. Pause to set the finish.";
        }
        if (marking)
        {
            return "Ride to the finish   /   Place it here, at least 100 ft from the start.";
        }
        if (owner == 0)
        {
            return new GArray
            {
                "Set start here, then ride to the summit.",
                "Set start here, then ride to the finish.",
                "Land the longest clean jump in 60 seconds, anywhere.",
                "Hold this hill for 60 seconds. Only uncontested time counts.",
                "Mark start and destination. Tow a teammate across the finish.",
                "Bump another rider to pass it on. Most time free wins.",
                "The starter is infected. Touch to spread. Survive the longest.",
                "Stay within 120 ft of the moving leader. Ride above 10 mph.",
                "Land spins, ride wheelies and link slides for 60 seconds.",
                "Mark a start. Place up to 16 gates as you ride, then mark a finish.",
                "Race two laps through the banked circuit.",
                "Race Heron Wash. Take the blue ford or the orange bank."
            }[kind].AsString();
        }
        if (phase == OPEN)
        {
            if (me == owner)
            {
                return "Start a 4-second countdown when everyone is ready.";
            }
            return race() ? "Join at the start, or keep riding to spectate." : "Join from here, or keep riding to spectate.";
        }
        return "Standings update live. Close the menu to return to the ride.";
    }

    public bool race()
    {
        return run.Race;
    }

    public double duration()
    {
        return run.Duration;
    }

    public void clear() => clear(false);
    public void clear(bool rematch)
    {
        run.Reset(rematch);
    }

    public void abandon(RideGame g)
    {
        if (owner == ((RoomRide)g.session).room.you)
        {
            clear();
        }
        else
        {
            playing = false;
            run.Withdraw(((RoomRide)g.session).room.you);
            marking = false;
        }
    }

    public void interrupted(RideGame g)
    {
        if (playing && new GArray { COUNT, LIVE, OPEN }.Contains(phase))
        {
            if (phase == LIVE && race() && score > 0.0)
            {
                return;
            }
            abandon(g);
            g.notify_user("Challenge entry withdrawn");
        }
    }

    public void place(RideGame g)
    {
        Machine m = g.riders[0].As<Machine>();
        Vector2 at = new Vector2(m.p.X, m.p.Z);
        if (m.disabled > 0.0 || !g.inside_area(at))
        {
            g.notify_user("Recover inside the district first");
            return;
        }
        if (kind == HERON)
        {
            if (!g.sand.field.Flooded || !HeronRun.Available(g.area_center, g.AreaExtent))
            {
                g.notify_user("Start a ride in Heron Wash to run this challenge");
                return;
            }
            start = HeronRun.Start;
            goal = HeronRun.Finish;
            open(g);
            return;
        }
        if (!marking)
        {
            start = at;
            if (race())
            {
                marking = true;
                g.resume();
                g.notify_user("Ride to the finish   /   Pause to set the gate");
                return;
            }
        }
        goal = at;
        if (kind == COURSE && (extra.flags.Length == 0 || extra.flags[^1].DistanceTo(at) < 15.24))
        {
            g.notify_user("Place a gate, then ride 50 ft to the finish");
            return;
        }
        if (race() && start.DistanceTo(goal) < 30.48)
        {
            g.notify_user("Place the finish at least 100 ft away");
            return;
        }
        open(g);
    }

    public void open(RideGame g)
    {
        clear(kind == COURSE);
        owner = ((RoomRide)g.session).room.you;
        serial = GD.RandRange(1, 2147483647);
        phase = OPEN;
        enroll(g);
    }

    public void enroll(RideGame g)
    {
        RoomLink room = ((RoomRide)g.session).room;
        if (copper != null && new GArray { TAG, MOTO }.Contains(kind))
        {
            copper.position(this);
        }
        else if (kind == HERON)
        {
            var ride = (RoomRide)g.session;
            var at = HeronRun.Start + Vector2.Right * HeronRun.GridLane(room.seats[room.you].AsInt32());
            ride.unhook(g);
            ride.discontinuity(g);
            g.riders[0].As<Machine>().spawn(at);
            run.Fork.Reset(at);
        }
        else if (race())
        {
            Vector2 unit = ((kind == COURSE && extra.flags.Length != 0 ? extra.flags[0] : goal) - start).Normalized();
            double yaw = Math.Atan2(unit.X, unit.Y);
            Vector2 lane = new Vector2(unit.Y, -unit.X);
            int seat = room.seats[room.you].AsInt32();
            // Alternating slots across a common line, 19.7 ft apart.
            int slot = (seat + 1) / 2 * (seat % 2 != 0 ? 1 : -1);
            Vector2 at = start + lane * (float)(slot * 6.0);
            if (!g.inside_area(at))
            {
                g.notify_user("Start line too close to the district edge");
                if (room.you == owner)
                {
                    clear();
                }
                return;
            }
            ((RoomRide)g.session).unhook(g);
            ((RoomRide)g.session).discontinuity(g);
            g.riders[0].As<Machine>().spawn(at, yaw);
        }
        playing = true;
        score = 0.0;
        roster[room.you] = 0.0;
        g.resume();
        g.notify_user(owner == room.you ? "Challenge open   /   Invite riders from the ride menu" : "Ready for the countdown");
    }

    public void press(RideGame g, string cmd)
    {
        if (cmd != "ok")
        {
            if (owner == 0 && !marking)
            {
                int step = cmd == "right" ? 1 : -1;
                do kind = Mathf.PosMod(kind + step, TYPES.Count);
                while (kind == MOTO || (kind == HERON &&
                    (!g.sand.field.Flooded || !HeronRun.Available(g.area_center, g.AreaExtent))));
            }
            return;
        }
        int me = ((RoomRide)g.session).room.you;
        if (owner == 0)
        {
            place(g);
        }
        else if (owner != me)
        {
            if (phase == OPEN && !playing)
            {
                enroll(g);
            }
            else if (playing && phase != RESULTS)
            {
                abandon(g);
                g.resume();
            }
            else
            {
                g.resume();
            }
        }
        else if (phase == OPEN)
        {
            if (new GArray { RESCUE, TAG, INFECTION, CONVOY }.Contains(kind) && roster.Count < 2)
            {
                g.notify_user("Wait for a teammate to join");
                return;
            }
            phase = COUNT;
            g.status_time = 0.0;
            elapsed = -4.0;
            g.resume();
        }
        else if (phase == RESULTS)
        {
            open(g);
        }
        else if (phase == LIVE)
        {
            phase = RESULTS;
            elapsed = duration();
            g.resume();
        }
        else
        {
            clear();
            g.resume();
        }
    }

    public bool held()
    {
        return playing && (race() || (copper != null && kind == TAG)) && new GArray { OPEN, COUNT }.Contains(phase);
    }

    // One compact, repeated beacon under the relay's 40 Hz budget with the
    // 30 Hz vehicle stream and 4 Hz worm. Non-vehicle frames are never retained
    // as sand history. No strings, scene paths or objects come from a peer.
    public byte[] packet(RideGame g)
    {
        byte[] @out = run.Beacon((uint)MAGIC, g.sand.clock + g.sand.sky_offset, g.riders[0].As<Machine>().livery, ((RoomRide)g.session).room.you, g.prefs.values[8].AsInt32(), g.atlas.has_pin, g.atlas.pin);
        @out = extra.extend(g, this, @out);
        if (copper != null && @out.Length == SIZE)
        {
            copper.write(@out, this);
        }
        else if (copper == null && @out.Length == SIZE && @out[49] == RoomPlay.EXT)
        {
            g.atlas.WriteTrails(@out);
            RoomRide.AdvertiseStart(@out, g.site);
        }
        return @out;
    }

    public void receive(RideGame g, int id, byte[] data)
    {
        RoomLink room = ((RoomRide)g.session).room;
        if (id == 0 || !room.seats.ContainsKey(id) || id == room.you || data.Length != SIZE || BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(0)) != MAGIC)
        {
            return;
        }
        if (copper != null && (data[49] == CampCodec || !copper.read(id, data)))
        {
            return;
        }
        if (copper == null && data[49] == RoomPlay.EXT) g.atlas.ReadTrails(g, data);
        if (data[49] == RoomPlay.EXT && data[50] < RidePreferences.NAMES.Count)
        {
            extra.names[id] = RidePreferences.NAMES[data[50]].AsString();
        }
        if (data[41] < 6)
        {
            liveries[id] = data[41];
        }
        float day = BinaryPrimitives.ReadSingleLittleEndian(data.AsSpan(4));
        // The coastal swell follows the same 720-second beacon even
        // under fixed lighting. Keep the local sediment clock untouched.
        if (id == new GArray(room.seats.Keys).Min().AsInt32() && day >= 0.0 && day <= 720.0)
        {
            double delta = Mathf.Wrap(day - g.sand.clock - g.sand.sky_offset, -360.0, 360.0);
            g.sand.sky_offset += !offset_ready ? delta : Math.Clamp(delta * .12, -.03, .03);
            offset_ready = true;
        }
        run.Receive(data, id, room.seats, copper != null, g.area_center, g.AreaExtent, g.sand.field.Flooded);
        if (run.Invitation)
        {
            g.notify_user(string.Format(CultureInfo.InvariantCulture, "{0}   /   Join from the ride menu", TYPES[kind].AsString()));
        }
        if (run.Countdown)
        {
            g.status_time = 0.0;
        }
        if (run.RingScores)
        {
            copper.scoreboard(this, data);
        }
    }

    public void step(RideGame g, double dt)
    {
        RoomLink room = ((RoomRide)g.session).room;
        delay -= dt;
        if (delay <= 0.0)
        {
            delay = RATE;
            room.send_frame(packet(g));
        }
        if (owner == 0)
        {
            return;
        }
        int me = room.you;
        if (!run.Advance(dt, owner, me, playing, room.seats))
        {
            if (run.Credit)
            {
                g.pit.book[0].AsGodotDictionary()["rounds"] = g.pit.book[0].AsGodotDictionary()["rounds"].AsInt32() + 1;
            }
            if (run.LostOwner)
            {
                g.notify_user("Challenge closed   /   Free ride continues");
            }
            if (run.Closed)
            {
                clear();
            }
            return;
        }
        if (new GArray { TAG, INFECTION }.Contains(kind))
        {
            extra.contacts(g, this, dt);
        }
        bool ring = copper != null && kind == TAG;
        if (ring)
        {
            copper.score_tag(this, dt);
        }
        else if (playing)
        {
            _score(g, dt);
        }
        run.CompleteTick(me, owner, playing && !ring);
    }

    public void _score(RideGame g, double dt)
    {
        if (new GArray { CONVOY, CROWN }.Contains(kind))
        {
            extra.sample(g, this);
        }
        int before = run.Next;
        bool towing = kind == RESCUE && g.tow.attached && roster.ContainsKey(((RoomRide)g.session).partner);
        run.ScoreTick(g.riders[0].As<Machine>().physics, ((RoomRide)g.session).room.you, owner, dt, start, goal, towing);
        if (run.Next != before)
        {
            g.notify_user(string.Format(CultureInfo.InvariantCulture, "Gate {0} / {1}", run.Next, extra.flags.Length));
        }
    }

    public GArray standings()
    {
        GArray ids = new GArray(roster.Keys);
        SortBy<int>(ids, (a, b) => { double x = roster[a].AsDouble(); double y = roster[b].AsDouble(); if (x == y) { return a < b; } return race() ? x > 0.0 && (y <= 0.0 || x < y) : x > y; });
        return ids;
    }

    public string label(double value)
    {
        if (kind == STUNT)
        {
            return string.Format(CultureInfo.InvariantCulture, "{0} PTS", (int)Math.Round((double)value, MidpointRounding.AwayFromZero));
        }
        if (kind == JUMP)
        {
            return string.Format(CultureInfo.InvariantCulture, "{0} FT", (int)Math.Round((double)(value / .3048), MidpointRounding.AwayFromZero));
        }
        return race() && value <= 0.0 ? "—" : string.Format(CultureInfo.InvariantCulture, "{0:F2} S", value);
    }

    public void draw(Node2D ui, Vector2 size) => draw(ui, size, false);
    public void draw(Node2D ui, Vector2 size, bool menu)
    {
        RideGame g = ui.Get("game").As<RideGame>();
        RoomLink room = ((RoomRide)g.session).room;
        if (owner == 0)
        {
            if (marking && !menu)
            {
                string key = g.controls.hint(g.controls.slots[0].AsInt32(), "gate");
                string undo = g.controls.hint(g.controls.slots[0].AsInt32(), "undo");
                ui.Call("txt", new Vector2((float)(size.X * .5), 156.0f), string.Format(CultureInfo.InvariantCulture, "{0}   FINISH      /      {1}   CANCEL", key, undo), 24, ui.Get("YELLOW").AsColor(), ui.Get("DISPLAY").As<Font>(), 1, 4);
            }
            return;
        }
        double x = size.X - 334.0;
        double y = menu ? 244.0 : 94.0;
        GArray ids = standings();
        int count = menu || phase == RESULTS ? ids.Count : Math.Min(3, ids.Count);
        string title = TYPES[kind].AsString().ToUpperInvariant();
        string caption = string.Format(CultureInfo.InvariantCulture, "{0} IN", ids.Count);
        if (phase == COUNT)
        {
            caption = elapsed >= 0.0 ? "GO" : ((int)Math.Ceiling((double)(-elapsed))).ToString();
        }
        else if (phase == LIVE)
        {
            caption = string.Format(CultureInfo.InvariantCulture, "{0:F1} S", race() ? elapsed : Math.Max(0.0, duration() - elapsed));
        }
        else if (phase == RESULTS)
        {
            caption = "RESULTS";
        }
        ui.Call("box", x, y, 298.0, 54.0 + 30.0 * count, new Color("081320db"));
        ui.Call("box", x, y, 5.0, 54.0 + 30.0 * count, ui.Get("ORANGE").AsColor());
        ui.Call("txt", new Vector2((float)(x + 16.0), (float)(y + 32.0)), title, 23, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
        ui.Call("txt", new Vector2((float)(x + 278.0), (float)(y + 32.0)), caption, 20, ui.Get("YELLOW").AsColor(), ui.Get("body").As<Font>(), 2);
        for (int i = 0; i < count; i++)
        {
            int id = ids[i].AsInt32();
            Color hue = id == room.you ? ui.Get("CYAN").AsColor() : ui.Get("PAPER").AsColor();
            string who = id != room.you ? extra.name_for(room, id) : "You";
            if (kind == DRAG)
            {
                who = string.Format(CultureInfo.InvariantCulture, "P{0}", room.seats.GetValueOrDefault(id, 0).AsInt32() + 1);
            }
            string entry = string.Format(CultureInfo.InvariantCulture, "{0:D2}   {1}", i + 1, who);
            ui.Call("txt", new Vector2((float)(x + 17.0), (float)(y + 62.0 + 30.0 * i)), entry, ui.Call("fit", entry, ui.Get("body").As<Font>(), 18, 151.0).AsInt32(), hue);
            if (kind == DRAG && roster[id].AsDouble() > 0.0)
            {
                ui.Call("txt", new Vector2((float)(x + 103.0), (float)(y + 62.0 + 30.0 * i)), string.Format(CultureInfo.InvariantCulture, "{0} MPH", trap.GetValueOrDefault(id, 0).AsInt32()), 16, ui.Get("DIM").AsColor());
            }
            ui.Call("txt", new Vector2((float)(x + 278.0), (float)(y + 62.0 + 30.0 * i)), label(roster[id].AsDouble()), 20, hue, ui.Get("body").As<Font>(), 2);
        }
        if (menu)
        {
            return;
        }
        if (phase == OPEN)
        {
            string text = !playing ? "PAUSE   /   JOIN" : (owner == room.you ? "PAUSE   /   START" : "WAITING FOR START");
            ui.Call("txt", new Vector2((float)(x + 148.0), (float)(y + 86.0 + 30.0 * count)), text, 23, ui.Get("CYAN").AsColor(), ui.Get("DISPLAY").As<Font>(), 1, 4);
        }
        Machine rider = g.riders[0].As<Machine>();
        if (rider.disabled > 0.0)
        {
            return;
        }
        if ((rider.bogged || g.tow.attached) && !(kind == RESCUE && phase == LIVE))
        {
            return;
        }
        if (playing && new GArray { COUNT, LIVE }.Contains(phase) && elapsed <= .75)
        {
            ui.Call("txt", new Vector2((float)(size.X * .5), 252.0f), elapsed < 0.0 ? ((int)Math.Ceiling((double)(-elapsed))).ToString() : "GO", 108, ui.Get("YELLOW").AsColor(), ui.Get("DISPLAY").As<Font>(), 1, 6);
            return;
        }
        if (playing && phase == LIVE && kind >= TAG)
        {
            ui.Call("txt", new Vector2((float)(size.X * .5), 151.0f), extra.cue(g, this), 25, ui.Get("YELLOW").AsColor(), ui.Get("DISPLAY").As<Font>(), 1, 4);
        }
        if (!playing || new GArray { JUMP, TAG, INFECTION, CONVOY, STUNT }.Contains(kind) || phase == RESULTS || (race() && score > 0.0))
        {
            return;
        }
        ChaseCamera camera = g.cameras[0].As<ChaseCamera>();
        if (kind == HERON && run.Fork.Line == 0 && !run.Fork.Missed)
        {
            ui.Call("fork_marker", camera, size, 82, run.Fork.Target, "FORD", ui.Get("CYAN"));
            ui.Call("fork_marker", camera, size, 82, run.Fork.Alternate, "BANK", ui.Get("ORANGE"));
            return;
        }
        Vector2 point = extra.target(this);
        Vector3 target = new Vector3(point.X, (float)(g.sand.height(point.X, point.Y) + 3.0), point.Y);
        Vector3 delta = target - camera.Position;
        Vector2 pos = new Vector2((float)(delta.Dot(camera.Basis.X) < 0.0 ? 85.0 : size.X - 85.0), (float)(size.Y * .49));
        if (!camera.IsPositionBehind(target))
        {
            pos = camera.UnprojectPosition(target) * size / camera.GetViewport().GetVisibleRect().Size;
            pos = pos.Clamp(new Vector2(92.0f, 215.0f), size - new Vector2(92.0f, 212.0f));
        }
        if (pos.X >= x - 69.0 && pos.Y < y + 141.0 + 30.0 * count)
        {
            pos.Y = (float)(y + 141.0 + 30.0 * count);
        }
        int range_ft = (int)Math.Round((double)(new Vector2(g.riders[0].As<Machine>().p.X, g.riders[0].As<Machine>().p.Z).DistanceTo(point) / .3048), MidpointRounding.AwayFromZero);
        ui.Call("txt", pos, "◆", 32, ui.Get("YELLOW").AsColor(), ui.Get("body").As<Font>(), 1, 4);
        string distance = string.Format(CultureInfo.InvariantCulture, "{0} FT", range_ft);
        if (kind == CLIMB)
        {
            int rise = (int)Math.Round((double)((target.Y - 3.0 - g.riders[0].As<Machine>().p.Y + g.riders[0].As<Machine>().com) / .3048), MidpointRounding.AwayFromZero);
            distance += string.Format(CultureInfo.InvariantCulture, "   /   {0:+0;-0;+0} FT", rise);
            pos.X = (float)Math.Clamp(pos.X, 134.0, size.X - 134.0);
        }
        else if (kind == RESCUE && !g.tow.attached)
        {
            distance = "ATTACH TOW";
        }
        ui.Call("txt", pos - new Vector2(0.0f, 36.0f), distance, 24, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>(), 1, 4);
    }
}
