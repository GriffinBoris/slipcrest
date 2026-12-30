#nullable disable
using Godot;
using System.Buffers.Binary;
using Slipcrest.Simulation.Multiplayer;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class SandStream : RefCounted
{
    public SandChannel channel = new SandChannel();
    public int sent
    {
        get => (int)channel.Sent;
        set => channel.Sent = value;
    }
    public int played
    {
        get => (int)channel.Played;
    }
    public bool missing
    {
        get => channel.Missing;
    }

    public bool receive(int number, byte[] batch)
    {
        return channel.Receive(number, batch);
    }

    public bool pump(RideSand s, double dt) => Replay(s, dt, -1);
    public bool drain(RideSand s) => drain(s, 16);
    public bool drain(RideSand s, int budget) => Replay(s, 0, Math.Max(0, budget));

    private bool Replay(RideSand s, double dt, int budget)
    {
        // Replay each wind and water sample at its original host tick.
        // Restore the predicted sky even when no soil has arrived.
        if (s.ViewTime != 0)
        {
            s.sky_offset = 0;
            s.sample_air();
        }
        bool ok = budget < 0
            ? channel.Pump(s.soil, dt, s.storm, s.fronts, s.sky_offset)
            : channel.Drain(s.soil, budget, s.storm, s.fronts, s.sky_offset);
        s.ShowSky();
        return ok;
    }

    public void acknowledge(RideSand s, int number, bool gap)
    {
        channel.Acknowledge(s.stream, number, gap);
    }

    public void _emit(FriendLink link, RideSand surface, int number)
    {
        byte[] payload = Array.Empty<byte>();
        Array.Resize(ref payload, 4);
        BinaryPrimitives.WriteUInt32LittleEndian(payload.AsSpan(0), (uint)number);
        AppendRange(ref payload, surface.history[number].AsByteArray());
        link.send(FriendLink.SOIL, payload);
    }

    public void flush(FriendLink link, RideSand surface, int now)
    {
        bool udp = link.socket != null;
        int retry = (int)channel.BeginSend(udp, now);
        if (retry != 0)
        {
            _emit(link, surface, retry);
        }
        for (int i = 0; i < 6; i++)
        {
            if (surface.batches <= sent || !link.can_send_soil())
            {
                break;
            }
            int number = (int)channel.Next(udp);
            if (number == 0)
            {
                break;
            }
            _emit(link, surface, number);
            if (string.IsNullOrEmpty(link.phase))
            {
                break;
            }
        }
    }
}
