using Godot;
using Slipcrest.Simulation.Multiplayer;
using Slipcrest.World;

namespace Slipcrest.Runtime;

/// <summary>Riders in a room, over wires that are slow, out of order and lose frames. Nobody rides. Whoever
/// runs it says where they are and pushes what lies and grows there.</summary>
internal sealed class RoomLab(double loss, ulong seed, Action<Sand> lay) : IDisposable
{
    internal const double Dt = 1.0 / 120;

    internal sealed class Seat(int id, Vector3 at)
    {
        internal readonly RoomSand Sand = new() { Rider = id, authority = true };
        internal readonly Vector3 At = at;
        internal int Id => id;
        internal Rubble Rubble => Sand.soil.Rubble!;
        /// <summary>Whether any of its frames get through. Without that it rides on alone.</summary>
        internal bool Linked { get; private set; } = true;

        internal void Drop()
        {
            Linked = false;
            Sand.clear_remote();
        }

        internal void Return()
        {
            Linked = true;
            Sand.repair.Advance(id, Sand.ticks);
        }
    }

    internal readonly List<Seat> Seats = [];
    internal readonly RandomNumberGenerator Rng = new() { Seed = seed };
    private readonly List<(int Due, Seat To, Seat From, byte[] Data)> _wire = [];
    internal int Ticks { get; private set; }
    /// <summary>What was sent so far: frames, records in them, bytes for these, the longest frame and the tick of the last record.</summary>
    internal (int Frames, int Told, int Bytes, int Most, int Last) Sent;

    internal Seat Join(int id, Vector3 at)
    {
        var seat = new Seat(id, at);
        lay(seat.Sand);
        Seats.Add(seat);
        return seat;
    }

    internal void Leave(Seat seat)
    {
        Seats.Remove(seat);
        seat.Sand.Dispose();
    }

    /// <summary>One tick for everybody.</summary>
    internal void Step()
    {
        foreach (var seat in Seats)
        {
            var link = new RoomLink { you = seat.Id };
            foreach (var other in Seats)
                if (other == seat || other.Linked && seat.Linked) link.seats[other.Id] = other.Id - 1;
            seat.Sand.Sync.Roster(link, seat.Sand.repair);
            link.Dispose();
            foreach (var (due, to, from, data) in _wire)
                if (due == Ticks && to == seat && seat.Linked) seat.Sand.Sync.Receive(seat.Sand, seat.Id, from.Id, data, from.At, seat.At);
            seat.Sand.settle(Dt);
            if (!seat.Sand.collect()) continue;
            var packet = new byte[RoomRepair.Budget];
            int size = seat.Sand.Sync.Encode(seat.Sand, seat.Id, seat.At, packet);
            bool some = (packet[25] & 128) != 0;
            int count = some ? packet[RoomRepair.Header + 4] : 0;
            Sent = (Sent.Frames + 1, Sent.Told + count, Sent.Bytes + (some ? 5 + 36 * count : 0), Math.Max(Sent.Most, size), count > 0 ? Ticks : Sent.Last);
            foreach (var other in Seats)
                if (other != seat && other.Linked && seat.Linked && Rng.Randf() >= loss) _wire.Add((Ticks + 2 + (int)(Rng.Randi() % 24), other, seat, packet));
        }
        _wire.RemoveAll(one => one.Due <= Ticks);
        Ticks++;
    }

    /// <summary>How many bodies somebody has moved, how many of them are not where the first one has them,
    /// to the last bit, and how far apart and differently turned they are at most.</summary>
    internal static (int Moved, int Differ, float Apart, float Turned) Compare(Rubble one, params ReadOnlySpan<Rubble> others)
    {
        int moved = 0, differ = 0;
        float apart = 0, turned = 0;
        var known = new HashSet<int>();
        foreach (ref readonly var stone in one.Stones) known.Add(one.Solids.Root(stone.Body));
        foreach (var other in others)
            foreach (ref readonly var stone in other.Stones) known.Add(one.Solids.Root(stone.Body));
        foreach (int i in known)
        {
            var here = one.Read(i);
            if (!one.Laid(here)) moved++;
            bool same = true;
            foreach (var other in others)
            {
                var there = other.Read(i);
                same &= here.Body == there.Body && here.At == there.At && here.Turn == there.Turn && !here.Moves && !there.Moves;
                apart = Math.Max(apart, here.At.DistanceTo(there.At));
                turned = Math.Max(turned, here.Turn.Z.DistanceTo(there.Turn.Z) + here.Turn.X.DistanceTo(there.Turn.X));
            }
            if (!same) differ++;
        }
        return (moved, differ, apart, turned);
    }

    public void Dispose()
    {
        foreach (var seat in Seats) seat.Sand.Dispose();
    }
}
