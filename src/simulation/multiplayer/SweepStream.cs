using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;

namespace Slipcrest.Simulation.Multiplayer;

/// <summary>
/// Four simulation ticks per pose. Pairs replay identical quantized contacts.
/// Room sweeps are previews of the writer's full-precision surface.
/// </summary>
public partial class SweepStream : RefCounted
{
    internal const int Stride = 30, Steps = 4, Capacity = 8;
    internal const double Limit = 32768;
    private readonly byte[] _data = new byte[Stride * Capacity];
    private int _length, _places = Capacity;
    public bool Authority { get; set; }
    public bool Overflow { get; set; }
    public PatchRepair? Repair { get; set; }

    // Wheels and chassis take priority over marks from a thrown rider.
    internal bool RoomForRider => Authority && _length < Stride * (Repair == null ? Capacity : 4);

    private static int Quantize(double x) => (int)Round(x, MidpointRounding.AwayFromZero);
    private static byte Pack(double x, int lower = 0) => (byte)Clamp(Quantize(x), lower, 255);

    // Godot encodes half samples by truncating the mantissa. Keep the wire
    // layout identical to PackedByteArray.encode_half on little endian peers.
    internal static void HalfAt(Span<byte> data, int offset, double x)
    {
        float value = (float)x;
        Half h = (Half)value;
        if ((float)h > value && value > 0) h = Half.BitDecrement(h);
        if ((float)h < value && value < 0) h = Half.BitIncrement(h);
        WriteHalfLittleEndian(data[offset..], h);
    }

    internal Vector3 Record(SandSimulation soil, Vector3 pos, Vector3 last, double width, double load, double slip,
        double rotation, double radius, double omega, Vector2 heading, double shear, double lateral, double loose,
        double plunge, double caught, double sink, double drive, int tread)
    {
        if (!Authority) return default;
        var delta = new Vector2(last.X - pos.X, last.Z - pos.Z);
        if (!SandSimulation.Moving(delta.Length() / SoilGrid.Pitch, slip, load)) return default;
        if (_length == Stride * _places)
        {
            Overflow |= _places == Capacity;
            return default;
        }
        var s = _data.AsSpan(_length, Stride);
        _length += Stride;
        WriteSingleLittleEndian(s, pos.X);
        WriteSingleLittleEndian(s[4..], pos.Z);
        HalfAt(s, 8, delta.X);
        HalfAt(s, 10, delta.Y);
        s[12] = Pack(width * 500, 1);
        s[13] = Pack(radius * 500, 1);
        HalfAt(s, 14, Min(load, 64));
        WriteInt16LittleEndian(s[16..], (short)Quantize(Mathf.Wrap(rotation, -PI, PI) * (32767 / PI)));
        s[18] = (byte)(128 + Sign(omega) * Clamp(Quantize(Abs(omega) * radius * 2), 1, 127));
        s[19] = (byte)Quantize(heading.Angle() * (128 / PI));
        bool body = shear == 0 && lateral == 0 && slip > 0;
        HalfAt(s, 20, body ? slip : shear);
        HalfAt(s, 22, lateral);
        s[24] = Pack(loose * 255);
        s[25] = Pack(plunge * 255);
        s[26] = Pack(caught * 170);
        s[27] = Pack(sink * 1000);
        s[28] = Pack(drive * 255);
        s[29] = body ? (byte)4 : (byte)tread;
        if (Repair == null) return Decode(soil, s);
        Repair.Local = true;
        var result = Repair.Active
            ? soil.Sweep(pos, last, width, load, slip, 1.0 / 120, rotation, radius, omega, heading,
                shear, lateral, loose, plunge, caught, sink, drive, tread)
            : Decode(soil, s);
        Repair.Local = false;
        return result;
    }

    internal int DrainInto(Span<byte> target)
    {
        int size = Min(target.Length, _length);
        _data.AsSpan(0, size).CopyTo(target);
        _length = 0;
        return size;
    }

    public byte[] Drain(int limit)
    {
        var data = new byte[Min(_length, Clamp(limit, 0, Capacity) * Stride)];
        DrainInto(data);
        return data;
    }

    private static double HalfAt(ReadOnlySpan<byte> s, int i) => (double)ReadHalfLittleEndian(s[i..]);
    internal static Vector2 Point(ReadOnlySpan<byte> s) => new(ReadSingleLittleEndian(s), ReadSingleLittleEndian(s[4..]));

    private static bool Valid(ReadOnlySpan<byte> s)
    {
        if (s.Length < Stride) return false;
        var p = Point(s);
        double dx = HalfAt(s, 8), dz = HalfAt(s, 10);
        return Abs(p.X) <= Limit && Abs(p.Y) <= Limit && dx * dx + dz * dz < .75 && HalfAt(s, 14) is >= 0 and <= 64
            && Abs(HalfAt(s, 20)) <= 320 && Abs(HalfAt(s, 22)) <= 200
            && s[12] >= 20 && s[13] >= 80 && s[29] <= 4;
    }

    public static bool ValidBatch(byte[] data)
    {
        int at = 0;
        for (int tick = 0; tick < Steps; ++tick)
        {
            if (at + 5 > data.Length || data[at] > Capacity) return false;
            int count = data[at];
            at += 5;
            for (int j = 0; j < count; ++j, at += Stride)
                if (!Valid(data.AsSpan(at)) && (at + Stride > data.Length || !StoneCode.Valid(data.AsSpan(at)))) return false;
        }
        return at == data.Length;
    }

    public static int ValidateRoom(byte[] data, int start, Vector3 center)
    {
        if (start < 18 || start >= data.Length || !center.IsFinite()) return -1;
        int at = start, last = start;
        var focus = new Vector2(center.X, center.Z);
        for (int i = 0; i < Steps; ++i)
        {
            int count = data[14 + i];
            if (count > 4 || at > data.Length - count * Stride) return -1;
            if (count != 0) last = at;
            for (int j = 0; j < count; ++j, at += Stride)
            {
                var contact = data.AsSpan(at);
                if (!Valid(contact) || Point(contact).DistanceSquaredTo(focus) > 144) return -1;
            }
        }
        return at == data.Length ? last : -1;
    }

    internal static Vector3 Decode(SandSimulation soil, ReadOnlySpan<byte> s)
    {
        var p = Point(s);
        var point = new Vector3(p.X, 0, p.Y);
        var previous = point + new Vector3((float)HalfAt(s, 8), 0, (float)HalfAt(s, 10));
        double radius = s[13] / 500.0, shear = HalfAt(s, 20), side = HalfAt(s, 22);
        return soil.Sweep(point, previous, s[12] / 500.0, HalfAt(s, 14), Abs(shear) + 1.27 * Abs(side), 1.0 / 120,
            ReadInt16LittleEndian(s[16..]) * (PI / 32767), radius, (s[18] - 128) / (2 * radius),
            Vector2.FromAngle((float)(s[19] * (PI / 128))), s[29] == 4 ? 0 : shear, side,
            s[24] / 255.0, s[25] / 255.0, s[26] / 170.0, s[27] / 1000.0, s[28] / 255.0, s[29] & 3);
    }
}
