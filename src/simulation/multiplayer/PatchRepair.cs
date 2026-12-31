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
    private const int Capacity = 8192, Quiet = 12, Limit = 1200;
    // A buried machine digs nearly two metres in a minute. Someone who arrives
    // later still needs that whole hole to pull it out.
    private const double Reach = 3;
    private struct Square
    {
        internal Vector2I Key;
        internal uint Tick, Published;
        internal ushort Owner;
        internal int Changed, Started, Advertised, Requested, Replied, Queued, Captured;
        internal bool Weather, Direct, Visible, Tread, Digging;
        internal byte Need, Send, Offers;
        internal bool Wide;
        internal float Distance;
        internal readonly bool Publishable => Direct || Visible;
    }

    private readonly Dictionary<Vector2I, int> _index = new(Capacity);
    private readonly Square[] _blocks = new Square[Capacity];
    // Immutable samples keep delayed requests and split replies on one revision
    // while the writer continues to simulate water and wind.
    private readonly short[] _surface = new short[Capacity * 256];
    private int _next, _now;
    private ushort _me;
    private uint _time = 1;
    internal uint Stamp => _time;
    internal bool Local, Preview;
    internal bool Active => _me != 0;
    internal int Retry = 76;
    public int Received { get; private set; }
    public int Sent { get; private set; }
    public int Pending { get; private set; }

    internal void Advance(int id, int tick)
    {
        _me = (ushort)id;
        _time += (uint)Max(0, tick - _now);
        _now = tick;
    }

    // Terrain order cannot run backwards when the sky changes source.
    // Catch up once on joining an older room, never chase packet jitter.
    internal void Align(uint stamp, int rtt)
    {
        if (stamp > _time + 84 && stamp < int.MaxValue)
            _time = stamp + (uint)(rtt / 2);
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

    internal void Queue(Vector2I cell, int count)
    {
        if (_index.TryGetValue(Key(cell), out int i))
            _blocks[i].Queued = Max(0, _blocks[i].Queued + count);
    }

    internal bool Moving(Vector2I cell)
    {
        if (!_index.TryGetValue(Key(cell), out int i)) return true;
        ref var b = ref _blocks[i];
        return b.Owner == _me && _now - b.Started < Limit;
    }

    // Move both sides together. Only a physical collapse can cross into a
    // different writer's settled square. Wind and waves follow the owner.
    internal bool CanMove(Vector2I cell, bool weather)
    {
        if (!_index.TryGetValue(Key(cell), out int i)) return true;
        ref var b = ref _blocks[i];
        return b.Owner == _me || b.Owner == 0 && !b.Direct ||
            !weather && b.Owner != 0 && b.Need == 0 && _now - b.Changed > 120;
    }

    internal void Changed(Vector2I cell, double height, double pressure)
    {
        ref var b = ref Find(Key(cell));
        if (b.Owner == 0)
        {
            b.Owner = _me;
            b.Tick = _time;
            b.Started = _now;
        }
        if (b.Offers == 0)
        {
            b.Visible |= Abs(height) >= .016 || pressure >= .07;
            return;
        }
        if (b.Weather) return;
        int value = _surface[_index[b.Key] * 256 + (cell.Y & 15) * 16 + (cell.X & 15)];
        if (Abs((value >> 3) * .032 - height) > .018 || Abs((value & 7) / 7d - pressure) > .085)
            b.Weather = true;
    }

    internal void Forget(int id)
    {
        for (int i = 0; i < _index.Count; ++i)
            if (_blocks[i].Owner == id)
            {
                _blocks[i].Need = 0;
                _blocks[i].Owner = 0;
                _blocks[i].Direct = false;
            }
    }

    // A preview never launches a second generation of grains or slides.
    internal bool Write(Vector2I cell, double pressure)
    {
        ref var b = ref Find(Key(cell));
        if (Preview)
        {
            if (b.Owner != 0 || b.Tick != 0) return false;
            b.Direct = true;
            return true;
        }
        if (!Local && b.Owner != 0 && b.Owner != _me && !CanMove(cell, false)) return false;
        if (b.Owner != _me || Local && (!b.Direct || _now - b.Changed >= Quiet))
        {
            b = new() { Key = b.Key, Tick = Max(_time, b.Tick + 1), Owner = _me,
                Queued = b.Queued, Started = _now, Captured = _now,
                Direct = Local || b.Direct || b.Tick != 0, Tread = b.Tread };
        }
        if (Local)
        {
            // A settling write may already have updated Changed this tick.
            // Keep ordering wheel cuts while serving the previous snapshot.
            b.Tick = Max(_time, b.Tick);
            b.Direct = true;
            b.Digging |= pressure < -.1;
            b.Tread |= b.Digging || pressure > .005;
        }
        if (Local || _now - b.Changed >= Quiet) b.Started = _now;
        b.Changed = _now;
        return true;
    }

    private void Capture(SandSimulation soil, int index)
    {
        ref var b = ref _blocks[index];
        var origin = b.Key * Block;
        for (int j = 0; j < 256; ++j)
        {
            var cell = origin + new Vector2I(j & 15, j >> 4);
            int height = (int)Round(soil.Pixel(cell) / .032);
            int packed = (int)Round(soil.PackedCell(cell) * 7);
            int value = (Clamp(height, -4096, 4095) << 3) | packed;
            _surface[index * 256 + j] = (short)value;
        }
        b.Published = b.Tick;
        b.Captured = _now;
        b.Weather = false;
        b.Visible = true;
    }

    private static void Put(Span<byte> dst, in Square b)
    {
        WriteInt16LittleEndian(dst, (short)b.Key.X);
        WriteInt16LittleEndian(dst[2..], (short)b.Key.Y);
        WriteUInt32LittleEndian(dst[4..], b.Published == 0 ? b.Tick : b.Published);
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
            if (b.Owner == _me)
            {
                if (!b.Publishable || (short)b.Key.X != b.Key.X || (short)b.Key.Y != b.Key.Y) continue;
                bool moving = _now - b.Started < Limit && (_now - b.Changed < Quiet || b.Queued > 0);
                bool changed = b.Tick != b.Published || b.Weather && !moving;
                if (b.Offers != 0 && changed && _now - b.Captured >= 96)
                {
                    // A queued reply for the old surface must not block a new offer.
                    if (b.Published == b.Tick) b.Tick = Max(_time, b.Tick + 1);
                    b.Offers = b.Send = 0;
                    b.Replied = 0;
                }
                // After half a second show a still-moving wheel cut too.
                if (moving && b.Offers == 0 && (!b.Digging || _now - b.Captured < 60)) continue;
            }
            if (b.Need != 0 || b.Send != 0) Pending++;
            bool offer = b.Owner == _me && (b.Offers == 0 || _now - b.Advertised >= (b.Offers < 3 ? 12 : 54));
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
            if (b.Offers == 0) Capture(soil, offers[i]);
            Put(dst[used..], b);
            used += 8;
            b.Advertised = _now;
            if (b.Offers < 3) ++b.Offers;
            if (!b.Tread && b.Offers == 2) b.Offers = 3;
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
            int length = Pack(_surface.AsSpan(replies[i] * 256, 256), mask, scratch);
            if (length + 11 > dst.Length - used && mask == 3)
            {
                mask = 1;
                length = Pack(_surface.AsSpan(replies[i] * 256, 256), mask, scratch);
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

    private int Priority(in Square b, bool offer)
    {
        if (!offer)
        {
            // Ask once before retrying. A nearby backlog must not monopolize
            // retries while a more distant revision waits for its first ask.
            if (b.Need != 0) return b.Requested;
            return b.Tread ? 0 : b.Direct ? 1 : 2;
        }
        // Announce every square once before any of them twice, wheel tracks
        // first. One request says nothing about the other observers, so repeat
        // recent squares nobody has asked for ahead of old tracks.
        int kind = b.Tread ? 0 : b.Direct ? 1 : 2;
        if (b.Offers < 3) return 3 * b.Offers + kind;
        int age = _now - b.Captured;
        if (b.Replied == 0 && b.Send == 0 && age < 600) return b.Tread ? 9 : 10;
        return age < 240 ? 11 : 12;
    }

    private void Rank(Span<int> order, ref int count, int index, bool offer)
    {
        ref var b = ref _blocks[index];
        int rank = Priority(b, offer), pos = count;
        while (pos > 0)
        {
            ref var other = ref _blocks[order[pos - 1]];
            int prior = Priority(other, offer);
            if (prior < rank || prior == rank && (offer && other.Advertised != b.Advertised
                ? other.Advertised < b.Advertised : other.Distance <= b.Distance)) break;
            if (pos < order.Length) order[pos] = order[pos - 1];
            --pos;
        }
        if (pos < order.Length) order[pos] = index;
        count = Min(count + 1, order.Length);
    }

    private readonly Vector2[] _recent = new Vector2[20];
    private readonly int[] _seen = new int[20];
    private int _cursor, _saved, _last = -30;

    private bool Nearby(Vector2 center, Vector2 eye)
    {
        if (_now - _last >= 30)
        {
            _recent[_cursor] = eye;
            _seen[_cursor] = _now;
            _cursor = (_cursor + 1) % _recent.Length;
            _saved = Min(_saved + 1, _recent.Length);
            _last = _now;
        }
        if (eye.DistanceSquaredTo(center) < 120 * 120) return true;
        for (int i = 0; i < _saved; ++i)
            if (_now - _seen[i] <= 600 && _recent[i].DistanceSquaredTo(center) < 120 * 120) return true;
        return false;
    }

    internal void Receive(SandSimulation soil, int sender, ReadOnlySpan<byte> src, Vector2 eye)
    {
        if (src.Length < 2 || src[0] > 8 || src[1] > 12 || src[0] * 8 + src[1] * 11 + 2 > src.Length) return;
        int at = 2;
        for (int i = 0; i < src[0]; ++i, at += 8)
        {
            var key = ReadKey(src[at..]);
            uint tick = ReadUInt32LittleEndian(src[(at + 4)..]);
            if (tick is 0 or > int.MaxValue || tick > _time + 240 || !Nearby(Center(key), eye)) continue;
            ref var b = ref Find(key);
            // A deposit too small to advertise cannot outrank a published cut.
            if ((b.Owner != _me || b.Publishable) && (tick < b.Tick || tick == b.Tick && sender <= b.Owner)) continue;
            b = new() { Key = key, Owner = (ushort)sender, Tick = tick, Changed = _now, Need = 3 };
        }
        for (int i = 0; i < src[1]; ++i, at += 11)
        {
            if (ReadUInt16LittleEndian(src[(at + 8)..]) != _me || !_index.TryGetValue(ReadKey(src[at..]), out int j)) continue;
            ref var b = ref _blocks[j];
            if (b.Owner != _me || b.Offers == 0) continue;
            uint requested = ReadUInt32LittleEndian(src[(at + 4)..]);
            if (requested < b.Published && _now - b.Advertised > 16)
                b.Offers = 1;
            if (requested == b.Published && (b.Replied == 0 || _now - b.Replied > 32))
                b.Send |= (byte)(src[at + 10] & 3);
        }
        if (at != src.Length) Install(soil, sender, src[at..], eye);
    }

    // Validate every requested record before publishing even the first row.
    // At most twelve records fit the sender's reply list.
    private readonly float[] _heights = new float[12 * 256];
    private readonly byte[] _pressure = new byte[12 * 256];

    private void Install(SandSimulation soil, int sender, ReadOnlySpan<byte> src, Vector2 eye)
    {
        Span<(int Slot, int Mask, int Length)> rows = stackalloc (int, int, int)[12];
        int count = 0;
        while (!src.IsEmpty)
        {
            if (src.Length < 11 || count == rows.Length) return;
            int size = ReadUInt16LittleEndian(src[9..]), mask = src[8];
            if (size == 0 || size + 11 > src.Length || mask is < 1 or > 3) return;
            var record = src[..(11 + size)];
            src = src[record.Length..];
            if (!_index.TryGetValue(ReadKey(record), out int i)) continue;
            ref var b = ref _blocks[i];
            if (b.Owner != sender || (b.Need & mask) == 0 || b.Tick != ReadUInt32LittleEndian(record[4..])) continue;
            if (!Nearby(Center(b.Key), eye))
            {
                // Stop retrying after the observer moves on. A later visit
                // can request this same revision again.
                b = new() { Key = b.Key };
                continue;
            }
            int length = mask == 3 ? 256 : 128;
            var heights = _heights.AsSpan(count * 256, length);
            var pressure = _pressure.AsSpan(count * 256, length);
            if (!Unpack(record[11..], heights, pressure)) return;
            var origin = Origin(b.Key, mask);
            for (int j = 0; j < length; ++j)
            {
                var cell = origin + new Vector2I(j & 15, j >> 4);
                if (Abs(heights[j] - soil.Pixel(cell)) > Reach || !soil.ValidSurface(cell, ref heights[j])) return;
            }
            rows[count++] = (i, mask, length);
        }
        for (int j = 0; j < count; ++j)
        {
            var (slot, mask, length) = rows[j];
            ref var b = ref _blocks[slot];
            if ((b.Need & mask) == 0) continue;
            soil.InstallRows(Origin(b.Key, mask), _heights.AsSpan(j * 256, length), _pressure.AsSpan(j * 256, length));
            b.Need &= (byte)~mask;
            ++Received;
        }
    }

    private static Vector2I Origin(Vector2I key, int mask) => key * Block + new Vector2I(0, mask == 2 ? 8 : 0);

    // 32 mm signed steps, three pressure bits, zero runs and a wide escape
    // for deep cuts. Worst case per half is 384 bytes. No image readback.
    private static int Pack(ReadOnlySpan<short> cells, int mask, Span<byte> dst)
    {
        if (mask != 3) cells = cells.Slice(mask == 1 ? 0 : 128, 128);
        int n = cells.Length, used = 0;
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

    private static bool Unpack(ReadOnlySpan<byte> src, Span<float> heights, Span<byte> pressure)
    {
        int n = 0, size = heights.Length;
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
                heights[n] = ReadInt16LittleEndian(src[(at + 1)..]) * .032f;
                at += 2;
            }
            else heights[n] = ((code >> 3) - 13) * .032f;
            pressure[n++] = (byte)Round((code & 7) * (255d / 7));
        }
        return n == size;
    }
}
