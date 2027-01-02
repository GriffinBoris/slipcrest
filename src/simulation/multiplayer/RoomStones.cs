using Godot;
using Slipcrest.World;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;

namespace Slipcrest.Simulation.Multiplayer;

/// <summary>Where the stones lie that somebody in a room has moved. Each rider tells of those
/// that their own machine has pushed, and whoever pushed one last is right. Now and then a
/// frame carries the sum of a list. Once two of them differ for a while, riders repeat what
/// they know, which makes up for lost frames and tells a newcomer of everything, beginning
/// with what lies nearest to them.</summary>
internal sealed class RoomStones
{
    private const int Header = 5, Stride = 6 + StoneCode.Bytes;
    /// <summary>More in one frame would leave no room for the largest piece of ground.</summary>
    private const int Most = 3;
    internal const int Largest = Header + Most * Stride;

    // So many frames a change may be on its way before anybody repeats it.
    private const int Patience = 15, Every = 16;
    // What changed within so many ticks may have got lost, and is repeated before all the rest.
    private const int Lately = 600;
    // Wood that goes over is told twice, so many ticks apart. Whoever has missed it would
    // have a tree in the way for seconds that is gone.
    private const int Again = 20;
    // So many of a list are repeated at first. Frames get lost, so each round begins anew with
    // what lies nearest, and goes so many times as far.
    private const int Few = 60, Wider = 4;

    private readonly Dictionary<uint, (uint Stamp, ushort Owner)> _last = [];
    private readonly Queue<(Rubble.Stone Stone, uint Stamp)> _falls = [];
    private int[] _order = [];
    private int _next, _much, _apart, _frame;
    private uint _said;
    /// <summary>The same for two riders who know the same of every stone.</summary>
    internal uint Sum { get; private set; }
    internal int Count => _last.Count;

    private static uint Mix(uint name, (uint Stamp, ushort Owner) last)
    {
        uint h = unchecked((name * 0x9E3779B1u ^ last.Stamp) * 0x85EBCA77u ^ last.Owner);
        h = unchecked((h ^ h >> 15) * 0x2C1B3C6Du);
        return h ^ h >> 13;
    }

    private void Keep(uint name, (uint Stamp, ushort Owner) last)
    {
        if (_last.TryGetValue(name, out var old)) Sum = unchecked(Sum - Mix(name, old));
        _last[name] = last;
        Sum = unchecked(Sum + Mix(name, last));
    }

    internal static uint Read(ReadOnlySpan<byte> src) => ReadUInt32LittleEndian(src);
    // A tree and what is left of it are one thing.
    private static uint Name(Rubble rubble, in Rubble.Stone stone) => rubble.Solids.Bodies[rubble.Solids.Root(stone.Body)].Key;

    /// <summary>Somebody has come who knows nothing yet. Nobody has to wait whether it is on its way.</summary>
    internal void Greet() => _apart = Patience;

    // The order in which the list is repeated for somebody who is there.
    private void Sort(Rubble rubble, uint now, Vector2 there)
    {
        var far = new float[rubble.Stones.Length];
        _order = new int[far.Length];
        for (int i = 0; i < far.Length; i++)
        {
            ref readonly var stone = ref rubble.Stones[i];
            bool fresh = _last.TryGetValue(Name(rubble, stone), out var last) && now < last.Stamp + Lately;
            (_order[i], far[i]) = (i, fresh ? 0 : there.DistanceSquaredTo(new(stone.At.X, stone.At.Z)));
        }
        Array.Sort(far, _order);
        (_order, _next, _much) = (_order[..Min(_much, _order.Length)], 0, Min(_order.Length, _much * Wider));
    }

    /// <summary>Write the sum, then what is new, then something of the list if somebody lacks it, who is
    /// at the place differs. Nothing at all as long as there is nothing to say.</summary>
    internal int Encode(Rubble? rubble, ushort me, uint now, Func<int, bool> rides, Vector2? differs, Span<byte> dst)
    {
        int count = 0;
        void Add(in Rubble.Stone stone, uint name, Span<byte> dst)
        {
            var row = dst.Slice(Header + count++ * Stride, Stride);
            WriteUInt32LittleEndian(row, _last[name].Stamp);
            WriteUInt16LittleEndian(row[4..], _last[name].Owner);
            StoneCode.Write(rubble!, stone, row[6..]);
        }
        for (int i = -1; rubble != null && count < Most && (i = rubble.News(i + 1)) >= 0;)
        {
            ref readonly var stone = ref rubble.Stones[i];
            uint name = Name(rubble, stone);
            bool known = _last.TryGetValue(name, out var last);
            // Whoever pushed it says where it came to rest, or anybody once they are gone.
            // That a tree has grown again is for the first one to say who finds it.
            if (!stone.Moves && !rubble.Laid(stone) && known && last.Owner != me && rides(last.Owner)) continue;
            Keep(name, (Max(now, last.Stamp + 1), me));
            var told = rubble.Tell(i);
            Add(told, name, dst);
            if (told.Moves && rubble.Solids.Bodies[told.Body].Wood != null) _falls.Enqueue((told, _last[name].Stamp));
        }
        while (rubble != null && count < Most && _falls.TryPeek(out var fall) && fall.Stamp + Again <= now)
        {
            _falls.Dequeue();
            uint name = Name(rubble, fall.Stone);
            if (_last[name] == (fall.Stamp, me)) Add(fall.Stone, name, dst);
        }
        if (differs == null) (_apart, _next, _much) = (0, _order.Length, Few);
        else _apart++;
        for (int i = 0; rubble != null && _apart > Patience && i < Few && i < rubble.Stones.Length && count < Most; i++)
        {
            if (_next == _order.Length) Sort(rubble, now, differs!.Value);
            ref readonly var stone = ref rubble.Stones[_order[_next++]];
            uint name = Name(rubble, stone);
            if (_last.ContainsKey(name)) Add(stone, name, dst);
        }
        if (count == 0 && Sum == _said && (Sum == 0 || ++_frame % Every != 0)) return 0;
        WriteUInt32LittleEndian(dst, _said = Sum);
        dst[4] = (byte)count;
        return Header + count * Stride;
    }

    /// <summary>Take over what is newer than the own list. Returns the length, or less than zero for nonsense.</summary>
    internal int Receive(Rubble? rubble, uint now, ReadOnlySpan<byte> src)
    {
        if (src.Length < Header || src[4] > Most || src.Length < Header + src[4] * Stride) return -1;
        int size = Header + src[4] * Stride;
        for (int at = Header; at < size; at += Stride)
        {
            var row = src.Slice(at, Stride);
            uint stamp = ReadUInt32LittleEndian(row);
            ushort owner = ReadUInt16LittleEndian(row[4..]);
            if (!StoneCode.Valid(row[6..])) return -1;
            // A newcomer has to learn the time of the room first.
            if (stamp == 0 || stamp > now + 240 || rubble == null || !StoneCode.Read(rubble, row[6..], out var stone)) continue;
            uint name = Name(rubble, stone);
            if (_last.TryGetValue(name, out var last) && (stamp < last.Stamp || stamp == last.Stamp && owner <= last.Owner)) continue;
            Keep(name, (stamp, owner));
            rubble.Put(stone);
        }
        return size;
    }
}
