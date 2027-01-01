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
    public const int EXT = ChallengeSession.Extension;
    public GDict names = new GDict();
    public ChallengeSession run { get; } = new();
    public GDict pins => run.Pins;
    public Vector2[] flags => run.Gates;
    public int next => run.Next;
    public int carrier => run.Carrier;
    public GDict sick => run.Sick;
    public bool alternate = false;

    public string name_for(RoomLink room, int id)
    {
        string seat = string.Format(CultureInfo.InvariantCulture, "P{0}", room.seats.GetValueOrDefault(id, 0).AsInt32() + 1);
        return names.ContainsKey(id) ? names[id].AsString() + " " + seat : seat;
    }

    public byte[] extend(RideGame g, byte[] packet)
    {
        alternate = !alternate;
        if (alternate && (run.Kind < Rally.TAG || run.Owner == 0))
        {
            var ride = (RoomRide)g.session;
            packet = ride.camp.extend(ride, packet);
        }
        return packet;
    }

    public Vector2[] course(RideGame g, byte[] data)
    {
        return ChallengeSession.Course(data, g.area_center, g.AreaExtent);
    }

    public void mark(RideGame g, Rally r)
    {
        if (flags.Length >= ChallengeSession.MaxGates)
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

    public Vector2 target()
    {
        return run.Kind == Rally.COURSE && next < flags.Length ? flags[next] : run.Goal;
    }

    public void sample(RideGame g)
    {
        run.BeginSample();
        long now = (long)Time.GetTicksMsec();
        foreach (Variant id in run.Roster.Keys)
        {
            if (id.AsInt32() == ((RoomRide)g.session).room.you)
            {
                run.Sample(id.AsInt32(), g.riders[0].As<Machine>().physics);
            }
            else
            {
                RoomRider peer = ((RoomRide)g.session).peers.GetValueOrDefault(id).As<RoomRider>();
                if (peer != null && (run.Kind == Rally.CROWN || now - peer.seen < 450))
                {
                    run.Sample(id.AsInt32(), peer.model.physics);
                }
            }
        }
    }

    public void contacts(RideGame g, double dt)
    {
        if (run.Owner == ((RoomRide)g.session).room.you)
        {
            sample(g);
            run.Contacts(dt);
        }
    }

    public string cue(RideGame g)
    {
        if (run.Kind == Rally.COURSE)
        {
            return next < flags.Length ? string.Format(CultureInfo.InvariantCulture, "GATE {0} / {1}", next + 1, flags.Length) : "FINISH";
        }
        else if (run.Kind == Rally.CONVOY)
        {
            return run.Owner == ((RoomRide)g.session).room.you ? "LEAD THE PACK" : "FOLLOW  /  120 FT";
        }
        else if (run.Kind == Rally.TAG)
        {
            return carrier == ((RoomRide)g.session).room.you ? "YOU'RE IT" : "EVADE  /  " + name_for(((RoomRide)g.session).room, carrier);
        }
        else if (run.Kind == Rally.INFECTION)
        {
            return sick.ContainsKey(((RoomRide)g.session).room.you) ? "INFECTED   /   CHASE" : "SURVIVE";
        }
        else if (run.Kind == Rally.STUNT)
        {
            return "LINK DRIFTS, AIR & WHEELIES";
        }
        return "";
    }
}
