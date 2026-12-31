using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;

namespace Slipcrest.Simulation.Multiplayer;

// Settled ground for the room link. Each cell is guessed from the ones before
// it and an adaptive arithmetic coder writes only what the guess missed. All
// of it is integer work, so every machine reads the same ground.
internal ref struct SquareCode
{
    // Odds of a one in 65536, measured on tracks of a bike, a rail and a truck.
    private static ReadOnlySpan<ushort> Start =>
    [
        1311, 12901, 16802, 22564, 21470, 33093, 1919, 1311, 4323, 1311, 1311,
        1311, 9732, 41299, 50873, 41612, 16869, 13858, 14841, 17667, 12109, 32768,
    ];
    internal const int Contexts = 22;
    private const int Rise = 0, RiseTail = 5, Pack = 11, PackTail = 15, Wide = 21, Long = 16;

    private readonly Span<ushort> _odds;
    private readonly Span<byte> _seen, _dst;
    private readonly ReadOnlySpan<byte> _src;
    private readonly bool _reading;
    private uint _low, _high = uint.MaxValue, _value;
    private int _used;

    private SquareCode(Span<ushort> odds, Span<byte> seen, Span<byte> dst, ReadOnlySpan<byte> src, bool reading)
    {
        Start.CopyTo(odds);
        seen.Clear();
        _odds = odds;
        _seen = seen;
        _dst = dst;
        _src = src;
        _reading = reading;
        if (reading) for (int i = 0; i < 4; ++i) _value = _value << 8 | Next(i);
    }

    // Ground too rough to guess goes out plain, two bytes a cell. The length
    // alone tells the two forms apart.
    internal static int Write(Span<short> cells, Span<byte> dst)
    {
        int plain = cells.Length * 2;
        var code = new SquareCode(stackalloc ushort[Contexts], stackalloc byte[Contexts], dst[..plain], default, false);
        code.Cells(cells);
        if (code._used + 1 < plain)
        {
            dst[code._used] = (byte)((code._low >> 24) + 1);
            return code._used + 1;
        }
        for (int i = 0; i < cells.Length; ++i) WriteInt16LittleEndian(dst[(2 * i)..], cells[i]);
        return plain;
    }

    internal static bool Read(ReadOnlySpan<byte> src, Span<short> cells)
    {
        if (src.Length == cells.Length * 2)
        {
            for (int i = 0; i < cells.Length; ++i) cells[i] = ReadInt16LittleEndian(src[(2 * i)..]);
            return true;
        }
        var code = new SquareCode(stackalloc ushort[Contexts], stackalloc byte[Contexts], default, src, true);
        return code.Cells(cells) && code._used + 1 == src.Length;
    }

    private bool Cells(Span<short> cells)
    {
        for (int i = 0; i < cells.Length; ++i)
        {
            bool first = (i & 15) == 0;
            int west = !first ? cells[i - 1] : i > 0 ? cells[i - 16] : 0;
            int north = i >= 16 ? cells[i - 16] : west;
            int corner = i >= 16 && !first ? cells[i - 17] : north;
            bool flat = (west | north | corner) == 0;
            int w = west >> 3, n = north >> 3, c = corner >> 3;
            int guess = c >= Max(w, n) ? Min(w, n) : c <= Min(w, n) ? Max(w, n) : w + n - c;
            int height = guess + Number(flat ? Rise : Rise + 1 + Min(3, Abs(w - c) + Abs(n - c)), RiseTail, (cells[i] >> 3) - guess);
            w = west & 7;
            n = north & 7;
            guess = (w + n + 1) / 2;
            int packing = guess + Number(flat && height == 0 ? Pack : Pack + 1 + Min(2, Abs(w - n)), PackTail, (cells[i] & 7) - guess);
            if (height is < -4096 or > 4095 || packing is < 0 or > 7) return false;
            cells[i] = (short)(height << 3 | packing);
        }
        return true;
    }

    // Zero or not, sign, then one step at a time. A cliff is written in full.
    private int Number(int zero, int tail, int value)
    {
        if (!Bit(zero, value != 0)) return 0;
        bool negative = Bit(tail, value < 0);
        int size = Abs(value), n = 1;
        while (n < Long && Bit(tail + Min(n, 5), size > n)) ++n;
        if (n == Long)
            for (int i = 13; i >= 0; --i)
                if (Bit(Wide, (size - Long >> i & 1) != 0)) n += 1 << i;
        return negative ? -n : n;
    }

    private bool Bit(int context, bool one)
    {
        int odds = _odds[context];
        uint split = _low + (_high - _low >> 16) * (uint)odds;
        if (_reading) one = _value <= split;
        if (one) _high = split;
        else _low = split + 1;
        odds += ((one ? 65536 : 0) - odds) / (_seen[context] + 5);
        _odds[context] = (ushort)Clamp(odds, 330, 65206);
        if (_seen[context] < 20) ++_seen[context];
        while ((_low ^ _high) >> 24 == 0)
        {
            if (_reading) _value = _value << 8 | Next(_used + 4);
            else if (_used < _dst.Length) _dst[_used] = (byte)(_low >> 24);
            ++_used;
            _low <<= 8;
            _high = _high << 8 | 255;
        }
        return one;
    }

    private readonly byte Next(int at) => at < _src.Length ? _src[at] : (byte)0;
}
