using Godot;
using Slipcrest.Simulation.Multiplayer;
using Slipcrest.World;
using Report = Godot.Collections.Dictionary;

namespace Slipcrest.Runtime;

// Stones that riders online knock about, over wires that are slow, out of order and lose frames.
public partial class HitsFixture
{
    /// <summary>Level firm turf.</summary>
    public Vector2 Lawn => new(-1245.7f, 1980);

    /// <summary>Loose stones in a square, the same for everyone who lays them out.</summary>
    public void Strew(Sand sand, string part, int side, float pitch, double height)
    {
        var solids = new LandmarkSolids();
        for (int i = 0; i < side * side; i++)
        {
            var at = Lawn + new Vector2(i % side - side / 2, i / side - side / 2) * pitch;
            Lay(solids, part, height, new(at.X, (float)sand.soil.Height(at.X, at.Y), at.Y), i * 2.4f, 2300, (uint)(i + 1));
        }
        solids.Settle();
        sand.soil.Rubble = new(sand.soil, solids);
    }

    private sealed class Seat(int id, int from, int until, RoomSand sand)
    {
        internal readonly RoomSand Sand = sand;
        internal int Id => id;
        internal Rubble Rubble => Sand.soil.Rubble!;
        internal bool Here(int t) => t >= from && t < until;
    }

    /// <summary>Knock a stone away as a machine does.</summary>
    private static void Shove(Rubble rubble, int body, Vector3 speed)
    {
        var stone = rubble.Read(body);
        stone.Velocity += speed;
        rubble.Knock(stone, default);
    }

    /// <summary>Four riders in a room. They push stones at will, also the same ones at the same time.
    /// The third one comes late, and the fourth leaves while a stone of its own still flies.</summary>
    public Report Room(double loss, ulong seed)
    {
        const int late = 1100, gone = 1500, quiet = 1700, end = 2600;
        var rng = new RandomNumberGenerator { Seed = seed };
        var seats = new Seat[4];
        for (int i = 0; i < seats.Length; i++)
        {
            seats[i] = new(i + 1, i == 2 ? late : 0, i == 3 ? gone : int.MaxValue, new() { Rider = i + 1, authority = true });
            Strew(seats[i].Sand, "stone0", 6, 4, .2);
        }
        var wire = new List<(int Due, Seat To, int From, byte[] Data)>();
        var at = new Vector3(Lawn.X, 0, Lawn.Y);
        int frames = 0, bytes = 0, told = 0, most = 0, last = 0;
        for (int t = 0; t < end; t++)
        {
            foreach (var seat in seats)
            {
                if (!seat.Here(t)) continue;
                var room = new RoomLink { you = seat.Id };
                foreach (var other in seats)
                    if (other.Here(t)) room.seats[other.Id] = other.Id - 1;
                seat.Sand.Sync.Roster(room, seat.Sand.repair);
                room.Dispose();
                foreach (var (due, to, from, data) in wire)
                    if (due == t && to == seat) seat.Sand.Sync.Receive(seat.Sand, seat.Id, from, data, at, at);
                // Somebody knocks a stone away about twice a second, or several do.
                if (t > 240 && t < quiet && rng.Randi() % 60 == 0 || t == gone - 6 && seat.Id == 4)
                    Shove(seat.Rubble, t == gone - 6 ? 35 : (int)(rng.Randi() % 36), new(rng.RandfRange(-4, 4), rng.RandfRange(0, 3), rng.RandfRange(-4, 4)));
                seat.Sand.settle(Dt);
                if (!seat.Sand.collect()) continue;
                var packet = new byte[RoomRepair.Budget];
                int size = seat.Sand.Sync.Encode(seat.Sand, seat.Id, at, packet);
                bool some = (packet[25] & 128) != 0;
                int count = some ? packet[RoomRepair.Header + 4] : 0;
                (frames, told, bytes, most) = (frames + 1, told + count, bytes + (some ? 5 + 36 * count : 0), Math.Max(most, size));
                if (count > 0) last = t;
                foreach (var other in seats)
                    if (other != seat && other.Here(t) && rng.Randf() >= loss) wire.Add((t + 2 + (int)(rng.Randi() % 24), other, seat.Id, packet));
            }
            wire.RemoveAll(one => one.Due <= t);
        }
        int differ = 0, moved = 0;
        float apart = 0, turned = 0;
        for (int i = 0; i < 36; i++)
        {
            var one = seats[0].Rubble.Read(i);
            bool same = true;
            foreach (var seat in seats.AsSpan(1, 2))
            {
                var two = seat.Rubble.Read(i);
                same &= one.At == two.At && !one.Moves && !two.Moves;
                apart = Math.Max(apart, one.At.DistanceTo(two.At));
                turned = Math.Max(turned, one.Turn.Z.DistanceTo(two.Turn.Z) + one.Turn.X.DistanceTo(two.Turn.X));
            }
            if (!same) differ++;
            if (one.At != seats[0].Rubble.Solids.Bodies[i].Pose.Origin) moved++;
        }
        foreach (var seat in seats) seat.Sand.Dispose();
        return new()
        {
            ["moved"] = moved, ["differ"] = differ, ["apart"] = apart, ["turned"] = turned, ["most"] = most, ["quiet"] = last - quiet,
            ["sums"] = seats.Take(3).Select(seat => seat.Sand.Stones.Sum).Distinct().Count(), ["told"] = told, ["rate"] = bytes / (double)frames * 30
        };
    }

    /// <summary>What somebody keeps of a list with a stone that lies on both islands and one that only lies there.</summary>
    public Report Stranger()
    {
        using RoomSand here = new() { authority = true }, there = new() { authority = true };
        Strew(here, "stone0", 2, 4, .2);
        Strew(there, "stone0", 6, 4, .2);
        foreach (int stone in (int[])[2, 30]) Shove(there.soil.Rubble!, stone, Vector3.Up * 3);
        for (int i = 0; i < 10; i++) there.settle(Dt);
        var frame = new byte[RoomStones.Largest];
        int size = there.Stones.Encode(there.soil.Rubble, 2, 100, _ => true, false, frame);
        int read = here.Stones.Receive(here.soil.Rubble, 100, frame.AsSpan(0, size));
        return new() { ["told"] = frame[4], ["read"] = read == size, ["moved"] = here.soil.Rubble!.Stones.Length, ["kept"] = here.Stones.Count };
    }

    /// <summary>How far the stones of two riders are apart, in metres, and how many of them have moved.</summary>
    public Report Compare(Sand a, Sand b)
    {
        Rubble one = a.soil.Rubble!, two = b.soil.Rubble!;
        int moved = 0, flying = 0;
        float apart = 0, turned = 0, far = 0;
        for (int i = 0; i < one.Solids.Bodies.Length; i++)
        {
            Rubble.Stone here = one.Read(i), there = two.Read(i);
            float way = here.At.DistanceTo(one.Solids.Bodies[i].Pose.Origin);
            if (way > 0) moved++;
            if (here.Moves || there.Moves) flying++;
            far = Math.Max(far, way);
            apart = Math.Max(apart, here.At.DistanceTo(there.At));
            turned = Math.Max(turned, here.Turn.Z.DistanceTo(there.Turn.Z) + here.Turn.X.DistanceTo(there.Turn.X));
        }
        return new() { ["moved"] = moved, ["flying"] = flying, ["far"] = far, ["apart"] = apart, ["turned"] = turned, ["listed"] = two.Stones.Length };
    }
}
