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
        var at = new Vector3(Lawn.X, 0, Lawn.Y);
        using var room = new RoomLab(loss, seed, sand => Strew(sand, "stone0", 6, 4, .2));
        var rng = room.Rng;
        foreach (int id in (int[])[1, 2, 4]) room.Join(id, at);
        for (int t = 0; t < end; t++)
        {
            if (t == late) room.Join(3, at);
            // Somebody knocks a stone away about twice a second, or several do.
            foreach (var seat in room.Seats)
                if (t > 240 && t < quiet && rng.Randi() % 60 == 0) Shove(seat.Rubble, (int)(rng.Randi() % 36), new(rng.RandfRange(-4, 4), rng.RandfRange(0, 3), rng.RandfRange(-4, 4)));
            if (t == gone - 6) Shove(room.Seats[2].Rubble, 35, Vector3.Up * 2);
            if (t == gone) room.Leave(room.Seats[2]);
            room.Step();
        }
        var (moved, differ, apart, turned) = RoomLab.Compare(room.Seats[0].Rubble, room.Seats[1].Rubble, room.Seats[2].Rubble);
        return new()
        {
            ["moved"] = moved, ["differ"] = differ, ["apart"] = apart, ["turned"] = turned, ["most"] = room.Sent.Most, ["quiet"] = room.Sent.Last - quiet,
            ["sums"] = room.Seats.Select(seat => seat.Sand.Stones.Sum).Distinct().Count(), ["told"] = room.Sent.Told, ["rate"] = room.Sent.Bytes / (double)room.Sent.Frames * 30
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
        int size = there.Stones.Encode(there.soil.Rubble, 2, 100, _ => true, null, frame);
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
