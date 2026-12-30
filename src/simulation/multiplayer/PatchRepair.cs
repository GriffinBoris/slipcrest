using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;

namespace Slipcrest.Simulation.Multiplayer;

// The last wheel to write a square owns its settled surface. The room tick
// and rider ID form one revision, independent of packet delivery order.
public partial class PatchRepair : RefCounted
{
    public const int Block = 16;
    public const double Step = Block * SoilGrid.Pitch;
    private const int Capacity = 8192, Quiet = 24;
    private struct Square
    {
        internal Vector2I Key;
        internal uint Tick;
        internal ushort Owner;
        internal int Changed, Advertised, Requested, Replied;
        internal byte Need, Send, Offers;
        internal bool Wide;
        internal float Distance;
    }

    private readonly Dictionary<Vector2I, int> _index = new(Capacity);
    private readonly Square[] _blocks = new Square[Capacity];
    private int _next, _now;
    private ushort _me;
    private uint _time;
    internal bool Local, Preview;
    internal bool Active => _me != 0;
    internal int Retry = 76;
    public int Received { get; private set; }
    public int Sent { get; private set; }
    public int Pending { get; private set; }

    internal void Advance(int id, int tick, double seconds)
    {
        _me = (ushort)id;
        _now = tick;
        _time = (uint)Max(1, Round(seconds * 120));
    }

    private ref Square Find(Vector2I key)
    {
        if (!_index.TryGetValue(key, out int slot))
        {
            slot = _next;
            _next = (_next + 1) % Capacity;
            if (_index.Count == Capacity) _index.Remove(_blocks[slot].Key);
            _index.Add(key, slot);
            _blocks[slot] = new() { Key = key };
        }
        return ref _blocks[slot];
    }

    private static Vector2I Key(Vector2I cell) => new(cell.X >> 4, cell.Y >> 4);
    private static Vector2 Center(Vector2I key) => ((Vector2)key + Vector2.One * .5f) * (float)Step;

    internal bool Open(Vector2I cell) => _index.TryGetValue(Key(cell), out int i) &&
        (_blocks[i].Owner == _me || _blocks[i].Owner == 0) && _now - _blocks[i].Changed < Quiet;

    internal void Forget(int id)
    {
        for (int i = 0; i < _index.Count; ++i)
            if (_blocks[i].Owner == id) _blocks[i].Need = 0;
    }

    // Check the actual edited cell, including shoulders across a tile seam.
    // A delayed preview or a wind strip must never reopen a sealed square.
    internal bool Write(Vector2I cell)
    {
        if (Preview)
        {
            ref var preview = ref Find(Key(cell));
            if (preview.Owner != 0) return false;
            preview.Changed = _now;
            return true;
        }
        if (!Local) return Open(cell);
        ref var b = ref Find(Key(cell));
        if (b.Owner == _me && b.Changed == _now) return true;
        b = new() { Key = b.Key, Tick = Max(_time, b.Tick + 1), Owner = _me, Changed = _now };
        return true;
    }

    private static void Put(Span<byte> dst, in Square b)
    {
        WriteInt16LittleEndian(dst, (short)b.Key.X);
        WriteInt16LittleEndian(dst[2..], (short)b.Key.Y);
        WriteUInt32LittleEndian(dst[4..], b.Tick);
    }

    private static Vector2I ReadKey(ReadOnlySpan<byte> src) => new(ReadInt16LittleEndian(src), ReadInt16LittleEndian(src[2..]));

    // The first two counts delimit offers and requests. Any remaining
    // records carry complete rows, so a loss never stalls other squares.
    internal int Encode(SandSimulation soil, Span<byte> dst, ReadOnlySpan<Vector2> eyes)
    {
        int used = 2;
        dst[..2].Clear();
        Pending = 0;
        if (_index.Count == 0 || eyes.IsEmpty) return used;
        Span<int> offers = stackalloc int[8], requests = stackalloc int[12], replies = stackalloc int[12];
        int n = 0, r = 0, s = 0;
        for (int i = 0; i < _index.Count; ++i)
        {
            ref var b = ref _blocks[i];
            if (b.Owner == _me && (_now - b.Changed < Quiet ||
                (short)b.Key.X != b.Key.X || (short)b.Key.Y != b.Key.Y)) continue;
            if (b.Need != 0 || b.Send != 0) Pending++;
            bool offer = b.Owner == _me && (b.Offers == 0 || _now - b.Advertised >= (b.Offers == 1 ? 12 : 54));
            bool need = b.Need != 0 && (b.Requested == 0 || _now - b.Requested >= Retry);
            if (!offer && !need && b.Send == 0) continue;
            var center = Center(b.Key);
            float range = float.PositiveInfinity;
            foreach (var eye in eyes) range = Min(range, center.DistanceSquaredTo(eye));
            if (range > 120 * 120 && b.Send == 0 && !need && _now - b.Changed > 600) continue;
            b.Distance = range;
            if (offer) Rank(offers, ref n, i, true);
            if (need) Rank(requests, ref r, i, false);
            if (b.Send != 0) Rank(replies, ref s, i, false);
        }
        // Reserve room for the largest possible half on the next send.
        if (s != 0 && _blocks[replies[0]].Wide)
        {
            n = Min(n, 2);
            r = Min(r, 2);
        }
        for (int i = 0; i < n; ++i)
        {
            ref var b = ref _blocks[offers[i]];
            Put(dst[used..], b);
            used += 8;
            b.Advertised = _now;
            if (b.Offers < 2) ++b.Offers;
            ++dst[0];
        }
        for (int i = 0; i < r; ++i)
        {
            ref var b = ref _blocks[requests[i]];
            Put(dst[used..], b);
            WriteUInt16LittleEndian(dst[(used + 8)..], b.Owner);
            dst[used + 10] = b.Need;
            used += 11;
            b.Requested = _now;
            ++dst[1];
        }
        Span<byte> scratch = stackalloc byte[3 * 256];
        for (int i = 0; i < s && dst.Length - used > 10; ++i)
        {
            ref var b = ref _blocks[replies[i]];
            int mask = b.Send;
            int length = Pack(soil, b.Key, mask, scratch);
            if (length + 11 > dst.Length - used && mask == 3)
            {
                mask = 1;
                length = Pack(soil, b.Key, mask, scratch);
            }
            if (length + 11 > dst.Length - used)
            {
                if (length + 11 > dst.Length - 2 - n * 8 - r * 11) b.Wide = true;
                continue;
            }
            Put(dst[used..], b);
            dst[used + 8] = (byte)mask;
            WriteUInt16LittleEndian(dst[(used + 9)..], (ushort)length);
            scratch[..length].CopyTo(dst[(used + 11)..]);
            used += 11 + length;
            b.Send &= (byte)~mask;
            b.Replied = _now;
            ++Sent;
        }
        return used;
    }

    private void Rank(Span<int> order, ref int count, int index, bool offer)
    {
        ref var b = ref _blocks[index];
        int pos = count;
        while (pos > 0)
        {
            ref var other = ref _blocks[order[pos - 1]];
            if (offer && b.Offers != other.Offers)
            {
                if (other.Offers < b.Offers) break;
            }
            else if (offer && other.Advertised != b.Advertised ? other.Advertised < b.Advertised :
                other.Distance <= b.Distance) break;
            if (pos < order.Length) order[pos] = order[pos - 1];
            --pos;
        }
        if (pos < order.Length) order[pos] = index;
        count = Min(count + 1, order.Length);
    }

    private readonly Vector2[] _recent = new Vector2[20];
    private int _cursor, _saved, _last = -30;

    private bool Nearby(Vector2 center, Vector2 eye)
    {
        if (_now - _last >= 30)
        {
            _recent[_cursor] = eye;
            _cursor = (_cursor + 1) % _recent.Length;
            _saved = Min(_saved + 1, _recent.Length);
            _last = _now;
        }
        if (eye.DistanceSquaredTo(center) < 120 * 120) return true;
        for (int i = 0; i < _saved; ++i)
            if (_recent[i].DistanceSquaredTo(center) < 120 * 120) return true;
        return false;
    }

    internal void Receive(SandSimulation soil, int sender, ReadOnlySpan<byte> src, Vector2 eye)
    {
        if (src.Length < 2 || src[0] * 8 + src[1] * 11 + 2 > src.Length) return;
        int at = 2;
        for (int i = 0; i < src[0]; ++i, at += 8)
        {
            var key = ReadKey(src[at..]);
            uint tick = ReadUInt32LittleEndian(src[(at + 4)..]);
            if (tick == 0 || tick > _time + 240 || !Nearby(Center(key), eye)) continue;
            ref var b = ref Find(key);
            if (tick < b.Tick || tick == b.Tick && sender <= b.Owner) continue;
            b = new() { Key = key, Owner = (ushort)sender, Tick = tick, Need = 3 };
        }
        for (int i = 0; i < src[1]; ++i, at += 11)
        {
            if (ReadUInt16LittleEndian(src[(at + 8)..]) != _me || !_index.TryGetValue(ReadKey(src[at..]), out int j)) continue;
            ref var b = ref _blocks[j];
            if (b.Owner == _me && b.Tick == ReadUInt32LittleEndian(src[(at + 4)..]) && _now - b.Changed >= Quiet &&
                (b.Replied == 0 || _now - b.Replied > 32))
                b.Send |= (byte)(src[at + 10] & 3);
        }
        while (at + 11 <= src.Length)
        {
            var record = src[at..];
            int size = ReadUInt16LittleEndian(record[9..]), mask = record[8];
            if (size + 11 > record.Length || mask is < 1 or > 3) return;
            at += size + 11;
            if (!_index.TryGetValue(ReadKey(record), out int i)) continue;
            ref var b = ref _blocks[i];
            if (b.Owner != sender || (b.Need & mask) == 0 || b.Tick != ReadUInt32LittleEndian(record[4..])) continue;
            if (!Unpack(soil, b.Key, mask, record.Slice(11, size))) return;
            b.Need &= (byte)~mask;
            ++Received;
        }
    }

    // 32 mm signed steps, three pressure bits, zero runs and a wide escape
    // for deep cuts. Worst case per half is 384 bytes. No image readback.
    private static int Pack(SandSimulation soil, Vector2I key, int mask, Span<byte> dst)
    {
        Span<int> cells = stackalloc int[256];
        int n = 0, used = 0;
        for (int i = mask == 2 ? 128 : 0; i < (mask == 1 ? 128 : 256); ++i)
        {
            var cell = key * Block + new Vector2I(i & 15, i >> 4);
            int h = (int)Round(soil.Pixel(cell) / .032), p = (int)Round(soil.PackedCell(cell) * 7);
            cells[n++] = (h << 3) | p;
        }
        for (int i = 0; i < n;)
        {
            int value = cells[i];
            if (value == 0)
            {
                int end = i + 1;
                while (end < Min(n, i + 16) && cells[end] == 0) ++end;
                dst[used++] = (byte)(223 + end - i);
                i = end;
                continue;
            }
            int stride = i >= 16 && cells[i - 16] == value ? 16 : 1;
            if (i >= stride && cells[i - stride] == value)
            {
                int end = i + 1;
                while (end < Min(n, i + 9) && cells[end] == cells[end - stride]) ++end;
                if (end - i >= 2)
                {
                    dst[used++] = (byte)((stride == 1 ? 238 : 214) + end - i);
                    i = end;
                    continue;
                }
            }
            int h = value >> 3;
            if (h is >= -13 and <= 13) dst[used++] = (byte)(value + 104);
            else
            {
                dst[used++] = (byte)(248 + (value & 7));
                WriteInt16LittleEndian(dst[used..], (short)Clamp(h, short.MinValue, short.MaxValue));
                used += 2;
            }
            ++i;
        }
        return used;
    }

    private static bool Unpack(SandSimulation soil, Vector2I key, int mask, ReadOnlySpan<byte> src)
    {
        Span<short> heights = stackalloc short[256];
        Span<byte> pressure = stackalloc byte[256];
        int n = 0, size = mask == 3 ? 256 : 128;
        for (int at = 0; at < src.Length; ++at)
        {
            int code = src[at];
            if (n >= size) return false;
            if (code is >= 224 and < 240)
            {
                int run = code - 223;
                if (n + run > size) return false;
                heights.Slice(n, run).Clear();
                pressure.Slice(n, run).Clear();
                n += run;
                continue;
            }
            if (code is >= 216 and < 248)
            {
                int stride = code < 224 ? 16 : 1;
                int run = (code & 7) + 2;
                if (n < stride || n + run > size) return false;
                for (int j = 0; j < run; ++j, ++n)
                {
                    heights[n] = heights[n - stride];
                    pressure[n] = pressure[n - stride];
                }
                continue;
            }
            if (code >= 248)
            {
                if (at + 2 >= src.Length) return false;
                heights[n] = ReadInt16LittleEndian(src[(at + 1)..]);
                at += 2;
            }
            else heights[n] = (short)((code >> 3) - 13);
            pressure[n++] = (byte)Round((code & 7) * (255d / 7));
        }
        if (n != size) return false;
        soil.InstallRows(key * Block + new Vector2I(0, mask == 2 ? 8 : 0), heights[..n], pressure[..n]);
        return true;
    }
}
