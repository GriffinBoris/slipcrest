#nullable disable
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using Slipcrest.Simulation.Multiplayer;

namespace Slipcrest.Runtime;

public partial class RideSand : Sand
{
    // Each four-tick batch contains the actual sweeps in solver order. A contact
    // occupies 30 bytes, so even two four-wheel machines fit in a 1 KiB datagram.
    // The host uses the same decoded values as the replica, including for roost.
    public const double DT = 1.0 / 120.0;
    public const int STRIDE = 30;
    public const int STEPS = 4;
    public const int MAX_HITS = 8;
    public const int WINDOW = 128;
    public const double LIMIT = 2.0 * Sand.PERIOD;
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

    public RideSand() : this(0) { }
    public RideSand(int seed_value) : base(seed_value)
    {
        history = stream.History;
        soil.Stream = stream;
    }

    public static new RideSand Create(int seed_value) => new(seed_value);
    public void finish(GArray pair)
    {
        stream.Finish(soil, pair[0].As<Machine>().p, pair[1].As<Machine>().p, storm, fronts, sky_offset, world_seed);
    }

    public static bool valid(byte[] batch)
    {
        return SweepStream.ValidBatch(batch);
    }

    public bool replay_batch(int number, byte[] batch)
    {
        return stream.ReplayBatch(soil, number, batch, storm, fronts, sky_offset, world_seed);
    }
}
