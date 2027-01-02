using Godot;
using Slipcrest.World;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;

namespace Slipcrest.Simulation.Multiplayer;

/// <summary>A stone in as many bytes as the sweep of a wheel: its name, its place, how it is
/// turned, how fast it goes and how it spins. One that lies has neither speed nor spin.</summary>
internal static class StoneCode
{
    internal const int Bytes = SweepStream.Stride;
    /// <summary>Where a sweep has its tread. None has this one.</summary>
    internal const byte Kind = 5;
    private const int Spin = 3;

    internal static void Write(Rubble rubble, in Rubble.Stone stone, Span<byte> dst)
    {
        WriteUInt32LittleEndian(dst, rubble.Solids.Bodies[stone.Body].Key);
        for (int i = 0; i < 3; i++)
        {
            WriteSingleLittleEndian(dst[(4 + 4 * i)..], stone.At[i]);
            WriteHalfLittleEndian(dst[(20 + 2 * i)..], (Half)stone.Velocity[i]);
            dst[26 + i] = unchecked((byte)(sbyte)Clamp(Round(stone.Spin[i] * Spin), -127, 127));
        }
        WriteUInt32LittleEndian(dst[16..], stone.Moves ? Pack(stone.Turn) : stone.Said);
        dst[29] = Kind;
    }

    internal static uint Name(ReadOnlySpan<byte> src) => ReadUInt32LittleEndian(src);

    internal static bool Valid(ReadOnlySpan<byte> src)
    {
        var (at, velocity, _) = Motion(src);
        return src[29] == Kind && at.Abs() is { X: <= (float)SweepStream.Limit, Y: <= (float)SweepStream.Limit, Z: <= (float)SweepStream.Limit } && velocity.Length() <= 200;
    }

    private static (Vector3 At, Vector3 Velocity, Vector3 Spin) Motion(ReadOnlySpan<byte> src)
    {
        Vector3 at = default, velocity = default, spin = default;
        for (int i = 0; i < 3; i++)
        {
            at[i] = ReadSingleLittleEndian(src[(4 + 4 * i)..]);
            velocity[i] = (float)ReadHalfLittleEndian(src[(20 + 2 * i)..]);
            spin[i] = unchecked((sbyte)src[26 + i]) / (float)Spin;
        }
        return (at, velocity, spin);
    }

    /// <summary>Read a stone, unless this island has none of that name.</summary>
    internal static bool Read(Rubble rubble, ReadOnlySpan<byte> src, out Rubble.Stone stone)
    {
        stone = default;
        if (!rubble.Solids.Find(Name(src), out int body)) return false;
        var (at, velocity, spin) = Motion(src);
        uint said = ReadUInt32LittleEndian(src[16..]);
        stone = new() { Body = body, At = at, Velocity = velocity, Spin = spin, Said = said, Turn = Turn(said), Moves = velocity != default || spin != default };
        stone.Bed = rubble.Depth(stone);
        // Four bytes do not say a turn to the last bit, and a tree stands again exactly as it did.
        if (rubble.Laid(stone)) stone = rubble.Laid(body);
        return true;
    }

    /// <summary>A turn in four bytes. The largest part of a quaternion follows from the others.</summary>
    internal static uint Pack(Basis turn)
    {
        var q = turn.GetRotationQuaternion();
        int most = 0;
        for (int i = 1; i < 4; i++)
            if (Abs(q[i]) > Abs(q[most])) most = i;
        uint packed = (uint)most;
        for (int i = 0; i < 4; i++)
            if (i != most) packed = packed << 10 | (uint)Clamp(Round((q[i] * (q[most] < 0 ? -1 : 1) * Sqrt(2) + 1) * 511.5), 0, 1023);
        return packed;
    }

    internal static Basis Turn(uint packed)
    {
        int most = (int)(packed >> 30);
        var q = new Quaternion();
        double rest = 1;
        for (int i = 3; i >= 0; i--)
        {
            if (i == most) continue;
            double part = ((packed & 1023) / 511.5 - 1) / Sqrt(2);
            packed >>= 10;
            q[i] = (float)part;
            rest -= part * part;
        }
        q[most] = (float)Sqrt(Max(0, rest));
        return new Basis(q.Normalized());
    }
}
