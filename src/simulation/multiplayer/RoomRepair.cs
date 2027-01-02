using Godot;
using Slipcrest.Simulation.Multiplayer;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;

namespace Slipcrest.Runtime;

// Keep all traffic in the existing pose envelope. One echo per pose gives
// each of nine followers a fresh round trip at least three times a second.
internal sealed class RoomRepair(double offset = 0)
{
    internal const int Header = 28, Budget = 480;
    // Set in the length of a frame in which stones come before the ground.
    private const int Stones = 1 << 15;
    internal static int Length(ReadOnlySpan<byte> src) => Header + (ReadUInt16LittleEndian(src[24..]) & ~Stones);
    private struct Peer
    {
        internal int Id, Received, Watching;
        internal uint Sent, Stones;
        internal Vector2 Eye;
    }
    private readonly Peer[] _peers = new Peer[RoomLink.CAP];
    private int _count, _next, _leader, _first;
    private bool _alone;
    internal const int WaitTicks = 180;
    internal int Source => _leader;
    /// <summary>Whether a newcomer may see the island. What lies nearby comes first, so a long list may go on.</summary>
    internal bool Enter(RoomSand sand, int waited) => Ready && Lacking(sand) == null || waited >= WaitTicks;
    internal void Show() => _clock.Show();
    internal bool Ready => _leader > 0 && (_leader == _me ? _alone || _count > 0 : _clock.Ready);
    private int _me;
    private readonly RideClock _clock = new(offset);

    internal void Roster(RoomLink room, PatchRepair repair)
    {
        _first = _me = room.you;
        _alone = room.seats.Count == 1;
        foreach (var seat in room.seats.Keys) _first = Min(_first, seat.AsInt32());
        for (int i = _count - 1; i >= 0; --i)
        {
            if (room.seats.ContainsKey(_peers[i].Id)) continue;
            repair.Forget(_peers[i].Id);
            _peers[i] = _peers[--_count];
        }
    }

    // Prefer the oldest running group, breaking close starts by seat ID.
    // A suspended or slow-loading member follows the continuing ride on return.
    private void Elect(int now)
    {
        int oldest = 0;
        foreach (ref readonly var peer in _peers.AsSpan(0, _count))
            if (now - peer.Received <= 300) oldest = Max(oldest, (int)peer.Sent - peer.Received);
        int leader = oldest <= 120 ? _me : int.MaxValue;
        foreach (ref readonly var peer in _peers.AsSpan(0, _count))
            if (now - peer.Received <= 300 && (int)peer.Sent - peer.Received >= oldest - 120)
                leader = Min(leader, peer.Id);
        if (now < WaitTicks && oldest <= 120) leader = _first;
        if (leader == _leader) return;
        _leader = leader;
        _clock.ChangeLeader();
    }

    internal void Step(RoomSand sand, int me)
    {
        Elect(sand.ticks);
        if (sand.ticks >= WaitTicks) Show();
        if (_clock.Ready && _leader != me)
            sand.sky_offset = _clock.Step();
        sand.repair.Advance(me, sand.ticks);
    }

    internal int Encode(RoomSand sand, int me, Vector3 at, Span<byte> dst)
    {
        WriteUInt32LittleEndian(dst[8..], (uint)sand.ticks);
        WriteUInt32LittleEndian(dst[12..], (uint)Round((sand.clock + sand.sky_offset) * 120));
        Span<Vector2> eyes = stackalloc Vector2[RoomLink.CAP];
        for (int i = 0; i < _count; ++i)
        {
            ref var rider = ref _peers[i];
            eyes[i] = rider.Watching == me ? new(at.X, at.Z) : rider.Eye;
            if (rider.Watching == 0 || rider.Watching == me) continue;
            for (int j = 0; j < _count; ++j)
                if (_peers[j].Id == rider.Watching) eyes[i] = _peers[j].Eye;
        }
        if (_count != 0)
        {
            ref var peer = ref _peers[_next++ % _count];
            int wait = sand.ticks - peer.Received;
            if (wait < 120)
            {
                WriteUInt16LittleEndian(dst[16..], (ushort)peer.Id);
                WriteUInt16LittleEndian(dst[18..], (ushort)(peer.Sent + wait));
            }
        }
        WriteUInt32LittleEndian(dst[20..], sand.repair.Stamp);
        int told = sand.Stones.Encode(sand.soil.Rubble, (ushort)me, sand.repair.Stamp, Rides, Lacking(sand), dst[Header..]);
        int size = told + sand.repair.Encode(sand.soil, dst[(Header + told)..], eyes[.._count]);
        WriteUInt16LittleEndian(dst[24..], (ushort)(told > 0 ? size | Stones : size));
        return Header + size;
    }

    // Where somebody is who knows something else of the stones.
    private Vector2? Lacking(RoomSand sand)
    {
        Vector2? eye = null;
        foreach (ref readonly var peer in _peers.AsSpan(0, _count))
            if (peer.Stones != sand.Stones.Sum && sand.ticks - peer.Received <= 300) eye = peer.Eye;
        return eye;
    }

    private bool Rides(int id)
    {
        foreach (ref readonly var peer in _peers.AsSpan(0, _count))
            if (peer.Id == id) return true;
        return false;
    }

    internal bool Fresh(int sender, uint tick)
    {
        foreach (ref readonly var peer in _peers.AsSpan(0, _count))
            if (peer.Id == sender) return tick > peer.Sent;
        return true;
    }

    internal void Receive(RoomSand sand, int me, int sender, ReadOnlySpan<byte> src, Vector3 at, Vector3 focus)
    {
        int i = 0;
        while (i < _count && _peers[i].Id != sender) ++i;
        if (i == _peers.Length) return;
        bool first = i == _count;
        if (first)
        {
            _peers[_count++] = new() { Id = sender };
            sand.Stones.Greet();
        }
        ref var peer = ref _peers[i];
        uint tick = ReadUInt32LittleEndian(src[8..]);
        uint sky = ReadUInt32LittleEndian(src[12..]);
        uint stamp = ReadUInt32LittleEndian(src[20..]);
        var news = src[Header..Length(src)];
        int told = (ReadUInt16LittleEndian(src[24..]) & Stones) == 0 ? 0 : sand.Stones.Receive(sand.soil.Rubble, sand.repair.Stamp, news);
        if (told < 0) return;
        if (first || tick > peer.Sent)
        {
            peer.Sent = tick;
            if (told > 0) peer.Stones = RoomStones.Read(news);
            peer.Received = sand.ticks;
            peer.Eye = new(at.X, at.Z);
            peer.Watching = ReadUInt16LittleEndian(src[26..]);
            Elect(sand.ticks);
            if (sender == _leader && ReadUInt16LittleEndian(src[16..]) == me)
            {
                int rtt = (sand.ticks - ReadUInt16LittleEndian(src[18..])) & 65535;
                if (rtt <= 84)
                {
                    sand.repair.Retry = Clamp(rtt + 18, 40, 96);
                    sand.repair.Align(stamp, rtt);
                }
                if (_clock.Observe(sand.ticks, rtt, sky, sand.clock))
                {
                    sand.sky_offset = _clock.Offset;
                    sand.sample_air();
                }
            }
        }
        sand.repair.Receive(sand.soil, sender, news[told..], new(focus.X, focus.Z));
    }
}
