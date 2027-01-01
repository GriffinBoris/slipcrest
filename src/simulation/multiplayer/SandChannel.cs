using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.Multiplayer.SweepStream;

namespace Slipcrest.Simulation.Multiplayer;

/// <summary>Sequencing, catch-up and retransmission of the reliable two-rider terrain stream.</summary>
public partial class SandChannel : RefCounted
{
    private readonly Dictionary<long, byte[]> _inbox = new();
    private int _cursor;
    private double _credit, _allowance = 6;
    private long _acked, _echo, _retransmit, _retryAt, _last = -1, _heard;
    public long Sent { get; set; }
    public long Received { get; private set; }
    public long Played { get; private set; }
    public bool Missing { get; private set; }

    public bool Receive(long number, byte[] batch)
    {
        if (number <= Played || _inbox.ContainsKey(number)) return true;
        if (number > Played + SweepStream.Window || !ValidBatch(batch)) return false;
        _inbox.Add(number, batch);
        // Request the next hole while earlier contacts are still playing.
        while (_inbox.ContainsKey(Received + 1)) ++Received;
        Missing = _inbox.Count > Received - Played;
        return true;
    }

    // Keep six ticks in reserve at 30 packets/s and spread bursts over frames.
    public bool Pump(SandSimulation soil, double dt, bool storm, bool fronts, double offset)
    {
        if (soil.Stream is not { } stream) return false;
        int ahead = _inbox.Count * Steps - stream.Ticks % Steps;
        double rate = 1 + Clamp((ahead - 6) * .035, -.15, .65);
        _credit = Min(8, _credit + dt / StepTime * rate);
        int budget = (int)Floor(_credit);
        _credit -= budget;
        return Drain(soil, budget, storm, fronts, offset);
    }

    public bool Drain(SandSimulation soil, int budget, bool storm, bool fronts, double offset)
    {
        if (soil.Stream is not { Authority: false } stream || stream.Applied != Played) return false;
        for (; _heard < Received; _heard++)
            if (soil.Rubble is { } rubble && _inbox.TryGetValue(_heard + 1, out var news)) Listen(rubble, _heard + 1, news);
        while (budget-- > 0 && _inbox.TryGetValue(Played + 1, out var batch))
        {
            _cursor = stream.ReplayStep(soil, batch, _cursor, storm, fronts, offset);
            if (_cursor == batch.Length)
            {
                _cursor = 0;
                _inbox.Remove(++Played);
            }
        }
        return true;
    }

    public void Acknowledge(SweepStream stream, long number, bool gap)
    {
        if (number < _acked || number > Sent) return;
        if (number > _acked)
        {
            _retransmit = _retryAt = 0;
            while (_acked < number) stream.History.Remove(++_acked);
        }
        Missing = gap;
    }

    // UDP needs a lost-tail timer as well as immediate gap recovery. A relay
    // already preserves order, but needs pacing to respect its frame limit.
    public long BeginSend(bool udp, long now)
    {
        if (_last >= 0) _allowance = Min(10, _allowance + (now - _last) * .032);
        _last = now;
        if (!udp || Sent <= _acked) return 0;
        if (_retryAt == 0) _retryAt = now + 200;
        if (now < _retransmit || (!Missing && now < _retryAt))
        {
            // Over a second behind, cover later losses without waiting a
            // round trip per hole. Echo each half-second-old batch at most once.
            if (Sent - _acked <= 30 || Sent == _echo) return 0;
            _echo = Sent;
            return Sent - 15;
        }
        _retransmit = now + 85;
        _retryAt = now + 200;
        Missing = false;
        return _acked + 1;
    }

    public long Next(bool udp)
    {
        if (!udp && _allowance < 1) return 0;
        if (!udp) _allowance--;
        return ++Sent;
    }
}
