#nullable disable
using Godot;
using Slipcrest.Simulation.Multiplayer;

namespace Slipcrest.Runtime;

public partial class RoomSand : RideSand
{
    public PatchRepair repair = new PatchRepair();
    internal RoomRepair Sync = new();
    internal readonly RoomStones Stones = new();
    internal int Rider;
    public RoomContacts contacts = new RoomContacts();
    public int backlog
    {
        get => contacts.Count;
    }
    public int peer_count
    {
        get => contacts.Peers;
        set => contacts.Peers = value;
    }

    public RoomSand()
    {
        stream.Repair = repair;
    }

    public void clear_remote()
    {
        contacts.ClearRemote();
        repair.Disconnect();
        Sync = new(sky_offset);
    }

    public bool collect()
    {
        contacts.Collect(stream, ticks);
        ticks += 1;
        return ticks % SweepStream.Steps == 0;
    }

    public byte[] packet(byte[] build, byte[] pose, int epoch, double disabled)
    {
        return contacts.Packet(build, pose, epoch, disabled);
    }

    public void receive(byte[] data, int start, Vector3 center)
    {
        contacts.Receive(data, start, center);
    }

    public override void settle(double dt, int budget)
    {
        if (Rider != 0) Sync.Step(this, Rider);
        base.settle(dt, contacts.Budget(budget, !in_flight.is_empty(), pending_slopes));
    }

    public void drain_contacts(Vector3 focus)
    {
        contacts.Drain(soil, focus);
    }
}
