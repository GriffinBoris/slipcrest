using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;

namespace Slipcrest.Runtime;

public partial class RoomRide
{
    // The directory accepts Razorback. Newer rooms also advertise their
    // exact start in two spare bytes of the regular free-ride beacon.
    // Only the place ID is shared. Each client looks up its own start grid.
    internal static bool UsesBeacon(int id) => id >= Places.Beach && Places.Get(id).Id == id;
    private const int Departure = 216;
    private const byte StartTag = 0x4b;
    private int _departure = -1, _inspected;
    private ulong _waitUntil;
    protected override int StartSite => base.StartSite == Places.Razor && _departure >= 0
        ? _departure : base.StartSite;

    internal static void AdvertiseStart(Span<byte> beacon, int site)
    {
        if (site != Places.Razor && !RoomRide.UsesBeacon(site)) return;
        beacon[Departure] = StartTag;
        beacon[Departure + 1] = (byte)site;
    }

    private bool WaitingForStart()
    {
        if (base.StartSite != Places.Razor || room.you == 1 || rally.copper != null) return false;
        // As with tide and terrain repair, use the oldest surviving member.
        // An old or silent room can only delay departure briefly. Keep the
        // incoming poses and contact history for normal processing on launch.
        int leader = room.you;
        foreach (var id in room.seats.Keys) leader = Min(leader, id.AsInt32());
        if (leader == room.you) return false;
        ulong now = Time.GetTicksMsec();
        if (_waitUntil == 0) _waitUntil = now + 1400;
        while (_inspected < room.incoming.Count)
        {
            var item = room.incoming[_inspected++];
            if (item.VariantType != Variant.Type.PackedByteArray) continue;
            var frame = item.AsByteArray().AsSpan();
            if (frame.Length != Rally.SIZE + 2 || ReadUInt16LittleEndian(frame) != leader ||
                ReadUInt32LittleEndian(frame[2..]) != Rally.MAGIC || frame[2 + 49] != RoomPlay.EXT) continue;
            int site = frame[2 + Departure + 1];
            if (frame[2 + Departure] == StartTag)
                _departure = site == Places.Razor || UsesBeacon(site) ? site : Places.Launch;
            return false;
        }
        return now < _waitUntil && room.incoming.Count < 512;
    }

    // Two columns follow the strand and fit the clear lane at Alder Flats.
    // The directory's seat gives simultaneous arrivals different positions.
    private static Vector2 Grid(int seat, float angle)
    {
        var along = new Vector2(Mathf.Sin(angle), Mathf.Cos(angle));
        return along * (12 - 7 * (seat / 2)) + along.Orthogonal() * (seat % 2 == 0 ? -3.5f : 3.5f);
    }

    private bool ClearLanding(RideGame g, Vector2 at)
    {
        if (!g.inside_area(at)) return false;
        var soil = ground.soil;
        double height = soil.Height(at.X, at.Y);
        if (!double.IsFinite(height) || (at.Y < Coast.Blend && height < .43) ||
            soil.Water(at.X, at.Y, height).Depth > .08 || soil.Support(at.X, at.Y).Y < .9f ||
            ground.normal(at.X, at.Y, 1.0).Y < .92 || !soil.Forest.Clear(at, 3) ||
            !BluffField.Clear(new(at.X, (float)height + 1, at.Y), 3)) return false;
        var obstacles = g.landscape.obstacles;
        if (obstacles.Deepest(new(at.X, (float)height + 1, at.Y), Vector3.Forward, 3, 0, obstacles.Obstacle(at)).W > 0)
            return false;
        foreach (var peer in peers)
        {
            var m = peer.Value.As<RoomRider>().model;
            if (m != null && at.DistanceSquaredTo(new(m.p.X, m.p.Z)) < 36) return false;
        }
        return true;
    }

    private bool FindLanding(RideGame g, Vector2 destination, float yaw, out Vector2 at)
    {
        int seat = room.seats[room.you].AsInt32();
        var first = destination + Grid(seat, yaw);
        at = first;
        if (ClearLanding(g, at)) return true;
        // A parked rider, a fresh excavation or standing water can occupy a
        // nominal spot. Search outside the grid before borrowing another bay.
        for (int ring = 1; ring <= 4; ring++)
            for (int j = 0; j < 12; j++)
            {
                at = first + Vector2.FromAngle(yaw + (seat + j * 5) * Mathf.Tau / 12) * (7 * ring);
                if (ClearLanding(g, at)) return true;
            }
        return false;
    }

    internal bool CanTravel => playing && rally.copper == null && !rally.playing && !rally.marking &&
        !room.recovering && !restoring && watching == 0 && partner == 0 && room.seats.ContainsKey(room.you);

    internal bool TravelTo(RideGame g, Vector2 destination)
    {
        if (!CanTravel || g.tow.attached) return false;
        float yaw = Places.Heading(destination);
        if (!FindLanding(g, destination, yaw, out var landing))
        {
            g.notify_user("No clear ground here. Choose another drop.");
            return false;
        }
        g.riders[0].As<Machine>().spawn(landing, yaw);
        discontinuity(g);
        return true;
    }
}
