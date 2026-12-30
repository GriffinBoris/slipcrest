#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using System.Buffers.Binary;
using Slipcrest.Simulation.Multiplayer;
using Slipcrest.World;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class Prediction : RefCounted
{
    public const int MAX_LEAD = 24;
    public InputTimeline timeline = new InputTimeline();
    public int ack
    {
        get => (int)timeline.Ack;
    }
    public int host_tick
    {
        get => (int)timeline.HostTick;
    }
    public WorldContacts landscape;

    public void reset_body()
    {
        timeline.ResetBody();
    }

    // Overlapping tails survive loss or frame coalescing without resending
    // a one-shot command or accepting positions from the client.
    public byte[] append_history(byte[] packet)
    {
        AppendRange(ref packet, timeline.Tail());
        return packet;
    }

    public void receive(byte[] packet)
    {
        timeline.Receive(packet);
    }

    public GArray consume(Machine m, GArray previous, bool paused)
    {
        byte[] sample = timeline.Consume(paused);
        if (sample.Length == 0)
        {
            return previous;
        }
        if (paused)
        {
            return RideState.REST;
        }
        m.air_assist = (sample[5] & 2) != 0;
        return RideState.decode_sample(sample);
    }

    public void step(GArray pair, GArray inputs, bool assist, bool ready)
    {
        if (pair[0].As<Machine>().sand is RideSand sand) sand.GuestStep(timeline.Sequence + 1);
        timeline.Step(pair[0].As<Machine>().physics, pair[1].As<Machine>().physics, pair[0].As<Machine>().sand.soil, landscape, RideState.sample(inputs, assist), ready);
    }

    public bool reconcile(GArray pair, Tow tow, byte[] data, bool continuous)
    {
        if (data.Length < RideState.CLOCK + 8)
        {
            return false;
        }
        uint confirmed = BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(RideState.CLOCK));
        uint tick = BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(RideState.CLOCK + 4));
        if (!timeline.Capture(pair[0].As<Machine>().physics, pair[1].As<Machine>().physics, confirmed, tick))
        {
            return false;
        }
        if (!RideState.apply(pair, tow, data, 1.0))
        {
            return false;
        }
        int echo = BinaryPrimitives.ReadUInt16LittleEndian(data.AsSpan(34));
        int now = (int)timeline.Sequence;
        if (tick != 0 && echo != 0 && pair[0].As<Machine>().sand is RideSand sand)
            sand.Sky.Observe(now, (now - echo) & 65535, tick, now * RideSand.DT);
        timeline.Reconcile(pair[0].As<Machine>().physics, pair[1].As<Machine>().physics, pair[0].As<Machine>().sand.soil, landscape, confirmed, tick, continuous);
        return true;
    }

    public void present(GArray pair)
    {
        timeline.Present(pair[0].As<Machine>().physics, pair[1].As<Machine>().physics);
    }

    public void restore(GArray pair)
    {
        timeline.Restore(pair[0].As<Machine>().physics, pair[1].As<Machine>().physics);
    }
}
