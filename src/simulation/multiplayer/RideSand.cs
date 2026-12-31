#nullable disable
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using Slipcrest.Simulation.Multiplayer;

namespace Slipcrest.Runtime;

internal sealed class RideClock(double offset = 0)
{
    private double _target = offset;
    private int _best = 120, _last;
    internal double Offset { get; private set; } = offset;
    internal bool Ready { get; private set; }

    private bool _visible;
    internal void Show() => _visible = true;

    internal void ChangeLeader()
    {
        _best = 120;
        _target = Offset;
    }

    // Echoes exclude the responder's waiting time. Ignore queued packets
    // after a stall and slew the offset by at most 0.4 ms per physics tick.
    internal bool Observe(int now, int rtt, uint remote, double local)
    {
        if (rtt is < 0 or > 84 || rtt > _best + 9 && now - _last <= 240) return false;
        _best = now - _last > 240 ? rtt : Math.Min(_best, rtt);
        _last = now;
        double sample = (remote + rtt * .5) / 120 - local;
        if (Ready)
        {
            _target += Math.Clamp(sample - _target, -.08, .08) * .18;
            return false;
        }
        _target = sample;
        Ready = true;
        if (_visible) return false;
        Offset = sample;
        return true;
    }

    internal double Step() => Offset += Math.Clamp(_target - Offset, -.0004, .0004);
}

public partial class RideSand : Sand
{
    internal readonly RideClock Sky = new();
    internal double ViewTime;
    private double _start;

    internal void GuestStep(long sequence)
    {
        if (sequence == 1) _start = clock - ticks * DT;
        ViewTime = _start + sequence * DT + Sky.Step();
        ShowSky();
    }

    internal void ShowSky()
    {
        if (ViewTime == 0) return;
        sky_offset = ViewTime - clock;
        sample_air();
    }

    // Each four-tick batch contains the actual sweeps in solver order. A contact
    // occupies 30 bytes, so even two four-wheel machines fit in a 1 KiB datagram.
    // The host uses the same decoded values as the replica, including for roost.
    public const double DT = 1.0 / 120.0;
    public const int STRIDE = 30;
    public const int STEPS = 4;
    public const double LIMIT = 32768.0;
    public SweepStream stream = new SweepStream();
    public bool authority
    {
        get => stream.Authority;
        set => stream.Authority = value;
    }
    public int ticks
    {
        get => stream.Ticks;
        set => stream.Ticks = value;
    }
    public int batches
    {
        get => stream.Batches;
    }
    public int applied
    {
        get => stream.Applied;
    }
    public GDict history;
    public bool overflow
    {
        get => stream.Overflow;
        set => stream.Overflow = value;
    }

    public RideSand()
    {
        history = stream.History;
        soil.Stream = stream;
    }

    public void finish(GArray pair)
    {
        stream.Finish(soil, pair[0].As<Machine>().p, pair[1].As<Machine>().p, storm, fronts, sky_offset);
    }

    public static bool valid(byte[] batch)
    {
        return SweepStream.ValidBatch(batch);
    }

    public bool replay_batch(int number, byte[] batch)
    {
        return stream.ReplayBatch(soil, number, batch, storm, fronts, sky_offset);
    }
}
