#nullable disable
using Godot;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;
using Slipcrest.Gameplay;

namespace Slipcrest.Runtime;

public partial class RoomPlay : RefCounted
{
    // Extra challenge data occupies reserved space in short room beacons.
    // Tags are decided by the organizer. Race timing stays local at 120 Hz.
    public const int EXT = 0xb8;
    public const int MAX_FLAGS = 16;
    public GDict names = new GDict();
    public ChallengeSession run = new ChallengeSession();
    public GDict pins;
    public Vector2[] flags
    {
        get => run.Gates;
        set => run.Gates = value;
    }
    public int next
    {
        get => run.Next;
    }
    public int carrier
    {
        get => run.Carrier;
        set => run.Carrier = value;
    }
    public GDict sick;
    public double grace
    {
        get => run.Grace;
        set => run.Grace = value;
    }
    public bool alternate = false;

    public RoomPlay()
    {
        pins = run.Pins;
        sick = run.Sick;
    }

    public string name_for(RoomLink room, int id)
    {
        string seat = string.Format(CultureInfo.InvariantCulture, "P{0}", room.seats.GetValueOrDefault(id, 0).AsInt32() + 1);
        return names.ContainsKey(id) ? names[id].AsString() + " " + seat : seat;
    }

    public byte[] extend(RideGame g, Rally r, byte[] packet)
    {
        alternate = !alternate;
        if (alternate && (r.kind < Rally.TAG || r.owner == 0))
        {
            var ride = (RoomRide)g.session;
            packet = ride.camp.extend(ride, packet);
            if (packet.Length == Rally.SIZE && r.copper == null && ((RoomRide)g.session).ground != null)
            {
                packet = ride.ground.repair.extend(ride, packet);
            }
        }
        return packet;
    }

    public Vector2[] course(RideGame g, byte[] data)
    {
        return ChallengeSession.Course(data, g.area_center, RideGame.HALF_WIDTH - 4.0);
    }

    public void mark(RideGame g, Rally r)
    {
        if (flags.Length >= MAX_FLAGS)
        {
            g.notify_user("16 gates placed   /   Pause to set finish");
            return;
        }
        Machine m = g.riders[0].As<Machine>();
        Vector2 point = new Vector2(m.p.X, m.p.Z);
        Vector2 last = flags.Length != 0 ? flags[^1] : r.start;
        if (m.disabled > 0.0 || !g.inside_area(point) || point.DistanceTo(last) < 15.24)
        {
            g.notify_user("Drive at least 50 ft to the next gate");
            return;
        }
        run.AddGate(point);
        g.notify_user(string.Format(CultureInfo.InvariantCulture, "Gate {0} placed   /   Pause to finish the route", flags.Length));
    }

    public Vector2 target(Rally r)
    {
        if (r.kind == Rally.HERON) return run.Fork.Target;
        return r.kind == Rally.COURSE && next < flags.Length ? flags[next] : r.goal;
    }

    public void sample(RideGame g, Rally r)
    {
        run.BeginSample();
        long now = (long)Time.GetTicksMsec();
        foreach (Variant id in r.roster.Keys)
        {
            if (id.AsInt32() == ((RoomRide)g.session).room.you)
            {
                run.Sample(id.AsInt32(), g.riders[0].As<Machine>().physics);
            }
            else
            {
                RoomRider peer = ((RoomRide)g.session).peers.GetValueOrDefault(id).As<RoomRider>();
                if (peer != null && (r.kind == Rally.CROWN || now - peer.seen < 450))
                {
                    run.Sample(id.AsInt32(), peer.model.physics);
                }
            }
        }
    }

    public void contacts(RideGame g, Rally r, double dt)
    {
        if (r.owner == ((RoomRide)g.session).room.you)
        {
            sample(g, r);
            run.Contacts(r.owner, dt);
        }
    }

    public string cue(RideGame g, Rally r)
    {
        if (r.kind == Rally.HERON)
        {
            var fork = run.Fork;
            if (fork.Missed) return "MISSED GATE    /    TURN BACK";
            if (fork.Line == 0) return fork.Label;
            if (fork.Next == HeronRun.Count) return FormattableString.Invariant($"{fork.Label}    /    FINISH   {r.score:F2} S");
            if (fork.Split > 0) return FormattableString.Invariant($"{fork.Label}    /    SPLIT   {fork.Split:F2} S");
            return $"{fork.Label}    /    GATE {fork.Next + 1} OF {HeronRun.Count}";
        }
        if (r.kind == Rally.COURSE)
        {
            return next < flags.Length ? string.Format(CultureInfo.InvariantCulture, "GATE {0} / {1}", next + 1, flags.Length) : "FINISH";
        }
        else if (r.kind == Rally.CONVOY)
        {
            return r.owner == ((RoomRide)g.session).room.you ? "LEAD THE PACK" : "FOLLOW  /  120 FT";
        }
        else if (r.kind == Rally.TAG)
        {
            return carrier == ((RoomRide)g.session).room.you ? "YOU'RE IT" : "EVADE  /  " + name_for(((RoomRide)g.session).room, carrier);
        }
        else if (r.kind == Rally.INFECTION)
        {
            return sick.ContainsKey(((RoomRide)g.session).room.you) ? "INFECTED   /   CHASE" : "SURVIVE";
        }
        else if (r.kind == Rally.STUNT)
        {
            return "LINK DRIFTS, AIR & WHEELIES";
        }
        return "";
    }
}
