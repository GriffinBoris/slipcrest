using Godot;
using Slipcrest.Simulation.Multiplayer;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;

namespace Slipcrest.Runtime;

// Keep all traffic in the existing pose envelope. One echo per pose gives
// each of nine followers a fresh round trip at least three times a second.
internal sealed class RoomRepair
{
    internal const int Header = 28, Budget = 480;
    private struct Peer
    {
        internal int Id, Received, Watching;
        internal uint Sent;
        internal Vector2 Eye;
    }
    private readonly Peer[] _peers = new Peer[RoomLink.CAP];
    private int _count, _next, _leader;
    internal bool Ready => _leader > 0 && (_leader == _me || _clock.Ready);
    private int _me;
    private readonly RideClock _clock = new();

    internal void Roster(RoomLink room, PatchRepair repair)
    {
        int leader = _me = room.you;
        foreach (var seat in room.seats.Keys) leader = Min(leader, seat.AsInt32());
        if (_leader != leader)
        {
            _leader = leader;
            _clock.ChangeLeader();
        }
        for (int i = _count - 1; i >= 0; --i)
        {
            if (room.seats.ContainsKey(_peers[i].Id)) continue;
            repair.Forget(_peers[i].Id);
            _peers[i] = _peers[--_count];
        }
    }

    internal void Step(RoomSand sand, int me)
    {
        if (Ready && _leader != me)
            sand.sky_offset = _clock.Step();
        sand.repair.Advance(me, sand.ticks, sand.clock + sand.sky_offset);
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
        if (_count != 0 && _leader == me)
        {
            ref var peer = ref _peers[_next++ % _count];
            WriteUInt16LittleEndian(dst[16..], (ushort)peer.Id);
            WriteUInt32LittleEndian(dst[18..], peer.Sent);
            WriteUInt16LittleEndian(dst[22..], (ushort)Clamp(sand.ticks - peer.Received, 0, ushort.MaxValue));
        }
        int size = sand.repair.Encode(sand.soil, dst[Header..], eyes[.._count]);
        WriteUInt16LittleEndian(dst[24..], (ushort)size);
        return Header + size;
    }

    internal void Receive(RoomSand sand, int me, int sender, ReadOnlySpan<byte> src, Vector3 at, Vector3 focus)
    {
        int i = 0;
        while (i < _count && _peers[i].Id != sender) ++i;
        if (i == _peers.Length) return;
        if (i == _count) _peers[_count++] = new() { Id = sender };
        ref var peer = ref _peers[i];
        uint tick = ReadUInt32LittleEndian(src[8..]);
        if (tick > peer.Sent)
        {
            peer.Sent = tick;
            peer.Received = sand.ticks;
            peer.Eye = new(at.X, at.Z);
            peer.Watching = ReadUInt16LittleEndian(src[26..]);
            if (sender == _leader && ReadUInt16LittleEndian(src[16..]) == me)
            {
                int elapsed = sand.ticks - (int)ReadUInt32LittleEndian(src[18..]);
                int rtt = elapsed - ReadUInt16LittleEndian(src[22..]);
                if (rtt is >= 0 and <= 84) sand.repair.Retry = Clamp(rtt + 18, 40, 96);
                if (elapsed is >= 0 and < 120 &&
                    _clock.Observe(sand.ticks, rtt, ReadUInt32LittleEndian(src[12..]), sand.clock))
                {
                    sand.sky_offset = _clock.Offset;
                    sand.sample_air();
                }
            }
        }
        sand.repair.Receive(sand.soil, sender, src.Slice(Header, ReadUInt16LittleEndian(src[24..])), new(focus.X, focus.Z));
    }
}
