using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Multiplayer;

/// <summary>
/// Four simulation ticks share one pose. Keep received frames intact until
/// their last sweep so contact replay never copies the entire packet per tire.
/// </summary>
public partial class RoomContacts : RefCounted
{
    private const int Stride = SweepStream.Stride, Steps = 4, Wheels = 4;
    private readonly byte[] _counts = new byte[Steps];
    private readonly byte[] _cuts = new byte[Steps * Wheels * Stride];
    public int CutBytes { get; private set; }

    public void Collect(SweepStream stream, int tick)
    {
        int slot = tick % Steps;
        if (slot == 0) CutBytes = 0;
        int size = stream.DrainInto(_cuts.AsSpan(CutBytes, Wheels * Stride));
        _counts[slot] = (byte)(size / Stride);
        CutBytes += size;
    }

    public byte[] Packet(byte[] build, byte[] pose, int epoch, double disabled)
    {
        byte[] frame = new byte[build.Length + 2 + Steps + pose.Length + CutBytes];
        build.CopyTo(frame, 0);
        int i = build.Length;
        frame[i++] = (byte)epoch;
        frame[i++] = (byte)Clamp(Ceiling(disabled * 30), 0, 255);
        _counts.CopyTo(frame, i);
        pose.CopyTo(frame, i + Steps);
        _cuts.AsSpan(0, CutBytes).CopyTo(frame.AsSpan(i + Steps + pose.Length));
        CutBytes = 0;
        return frame;
    }

    private readonly record struct PacketInfo(byte[] Data, int Start, int Last, Vector2 Center, long Tick, ushort Sender);
    private const int Capacity = 512, LookAhead = 24;
    private readonly PacketInfo[] _queue = new PacketInfo[Capacity];
    private int _first;
    private bool _reduced;
    private long _tick, _protected = -8, _busyUntil = -1;
    public int Count { get; private set; }
    public int Cursor { get; private set; }
    public int Peers { get; set; }
    public int Prioritized { get; private set; }
    public int Thinned { get; private set; }
    public int BankPasses { get; private set; }
    private bool Congested => Peers >= 4 && _tick <= _busyUntil;
    private readonly float[] _applied = new float[12];
    private int _hits;
    public float[] AppliedX() => _applied.AsSpan(0, _hits).ToArray();

    public void ClearRemote()
    {
        Array.Clear(_queue);
        _first = Count = Cursor = _hits = 0;
        _reduced = false;
        _protected = -8;
        _busyUntil = -1;
    }

    private ref PacketInfo At(int index) => ref _queue[(_first + index) % Capacity];

    private void Pop()
    {
        At(0) = default;
        _first = (_first + 1) % Capacity;
        --Count;
        Cursor = 0;
        _reduced = false;
    }

    public void Receive(byte[] data, int start, Vector3 center)
    {
        int last = SweepStream.ValidateRoom(data, start, center);
        if (last < 0) return;
        if (Count == Capacity) Pop();
        At(Count++) = new(data, start, last, new(center.X, center.Z), _tick, ReadUInt16LittleEndian(data));
    }

    // Rank only the first packet from each sender. A FIFO slot every
    // fourth tick and an age bias prevent starvation.
    private void Prioritize(Vector2 eye)
    {
        if (Count < 3 || _tick % 4 == 0) return;
        Span<ushort> seen = stackalloc ushort[LookAhead];
        double best = double.PositiveInfinity;
        int chosen = 0, n = 0;
        for (int i = 0; i < Min(LookAhead, Count); ++i)
        {
            ref readonly var packet = ref At(i);
            if (seen[..n].Contains(packet.Sender)) continue;
            seen[n++] = packet.Sender;
            double rank = Min(3600, eye.DistanceSquaredTo(packet.Center)) - Min(60, _tick - packet.Tick) * 24;
            if (rank >= best) continue;
            best = rank;
            chosen = i;
        }
        if (chosen == 0) return;
        var item = At(chosen);
        for (int i = chosen; i > 0; --i) At(i) = At(i - 1);
        At(0) = item;
        ++Prioritized;
    }

    private void SelectSweep(in PacketInfo packet, Vector2 eye, bool flush)
    {
        Cursor = packet.Start;
        double gap = SweepStream.Point(packet.Data.AsSpan(Cursor)).DistanceSquaredTo(eye);
        bool busy = flush || Count > 12 || Congested;
        bool preserve = gap < 18 * 18 && _tick - _protected >= (Congested ? 9 : 5) && Count < 26;
        if (gap > 400 * 400 || (gap > 70 * 70 && Count > 5) || (busy && !preserve))
        {
            // Drop whole sweeps under pressure. Alternating individual
            // contacts would omit the same side of every four-wheeler.
            Cursor = packet.Last;
            _reduced = Peers >= 4 && gap > 8 * 8;
            if (_reduced) ++BankPasses;
            ++Thinned;
        }
        else if (busy) _protected = _tick;
    }

    public int Budget(int budget, bool airborne, int slopes) => Congested && airborne && slopes > 3000
        ? Min(budget, 22 + (int)Round(66 * Smooth(40000, 68000, slopes), MidpointRounding.AwayFromZero)) : budget;

    public void Drain(SandSimulation soil, Vector3 focus)
    {
        ++_tick;
        _hits = 0;
        if (Peers >= 4 && (Count > 5 || (soil.Pending > 12000 && Count >= 3))) _busyUntil = _tick + 30;
        int budget = Congested ? 10 : 12;
        var eye = new Vector2(focus.X, focus.Z);
        bool flush = Count > 18;
        if (Cursor == 0) Prioritize(eye);
        while (budget > 0 && Count > 0)
        {
            ref readonly var packet = ref At(0);
            if (Cursor == 0) SelectSweep(packet, eye, flush);
            while (Cursor < packet.Data.Length && budget > 0)
            {
                var contact = packet.Data.AsSpan(Cursor, Stride);
                if (_reduced)
                {
                    var sweep = new Vector2((float)ReadHalfLittleEndian(contact[8..]), (float)ReadHalfLittleEndian(contact[10..]));
                    soil.BankOnly = sweep.LengthSquared() > SoilGrid.Pitch * SoilGrid.Pitch;
                }
                var point = SweepStream.Point(contact);
                _applied[_hits++] = point.X;
                soil.Stream?.Repair?.Touch(point, soil.Clock);
                SweepStream.Decode(soil, contact);
                Cursor += Stride;
                --budget;
            }
            soil.BankOnly = false;
            if (Cursor == packet.Data.Length) Pop();
        }
    }
}
