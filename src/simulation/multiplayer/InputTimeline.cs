using System.Buffers.Binary;
using Godot;
using static System.Math;

namespace Slipcrest.Simulation.Multiplayer;

/// <summary>Guest control history and host input playout. All ticks are guest ticks.</summary>
public partial class InputTimeline : RefCounted
{
    internal const int Bytes = 6;
    internal const int Window = 12;
    internal const int Limit = 24;
    private readonly byte[] _history = new byte[Limit * Bytes];
    private readonly byte[] _remote = new byte[Window * Bytes];
    private long _newest, _next;
    public long Sequence { get; private set; }
    public long Ack { get; set; }
    public int Stored { get; private set; }

    public void ResetBody()
    {
        _elapsed = _lead = 0;
        _acceleration = default;
        foreach (var view in _views)
        {
            view.Shift = default;
            view.Turn = Quaternion.Identity;
        }
        Stored = 0;
        _next = _newest + 1;
    }

    public void Record(byte[] sample)
    {
        if (sample.Length != Bytes) throw new ArgumentException("Expected a six-byte control sample");
        sample.CopyTo(_history, (int)(Sequence % Limit) * Bytes);
        ++Sequence;
        Stored = Min(Stored + 1, Limit);
    }

    public byte[] Recent(int offset) => InputAt(offset).ToArray();

    private ReadOnlySpan<byte> InputAt(int offset)
    {
        if ((uint)offset >= Stored) throw new ArgumentOutOfRangeException(nameof(offset));
        int start = (int)((Sequence - 1 - offset) % Limit) * Bytes;
        return _history.AsSpan(start, Bytes);
    }

    public byte[] Tail()
    {
        int count = Min(Window, Stored);
        if (count == 0) return [];
        byte[] result = new byte[4 + count * Bytes];
        BinaryPrimitives.WriteUInt32LittleEndian(result, (uint)Sequence);
        for (int i = 0; i < count; i++)
        {
            int slot = (int)((Sequence - count + i) % Limit);
            _history.AsSpan(slot * Bytes, Bytes).CopyTo(result.AsSpan(4 + i * Bytes));
        }
        return result;
    }

    // The packet parser validates sample values. Bound the copy here too,
    // including the case of a huge jump in a remote sequence number.
    public void Receive(byte[] packet)
    {
        int len = packet.Length - 20;
        if (len <= 0 || len > Window * Bytes || len % Bytes != 0) return;
        long newest = BinaryPrimitives.ReadUInt32LittleEndian(packet.AsSpan(16));
        long first = newest - len / Bytes + 1;
        if (newest <= _newest || first <= 0) return;
        long capacity = Clamp(newest - _newest + 2, 8, Window);
        long oldest = Max(first, newest - capacity + 1);
        _newest = newest;
        _next = Max(Ack + 1, oldest);
        for (long tick = _next; tick <= newest; tick++)
        {
            int start = 20 + (int)(tick - first) * Bytes;
            packet.AsSpan(start, Bytes).CopyTo(_remote.AsSpan((int)(tick % Window) * Bytes));
        }
    }

    public byte[] Consume(bool paused)
    {
        if (_next == 0 || _next > _newest) return [];
        Ack = paused ? _newest : _next;
        _next = Ack + 1;
        return _remote.AsSpan((int)(Ack % Window) * Bytes, Bytes).ToArray();
    }
}
