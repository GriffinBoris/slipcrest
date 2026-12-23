#nullable disable
using Godot;
using Slipcrest.Simulation.Multiplayer;

namespace Slipcrest.Runtime;

public partial class RoomSand : RideSand
{
    public RoomRepair repair = new RoomRepair();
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

    public RoomSand() : this(0) { }
    public RoomSand(int seed_value) : base(seed_value)
    {
        stream.Repair = repair.patches;
    }

    public static new RoomSand Create(int seed_value) => new(seed_value);
    public void clear_remote()
    {
        contacts.ClearRemote();
        repair = new RoomRepair();
        stream.Repair = repair.patches;
    }

    public bool collect()
    {
        contacts.Collect(stream, ticks);
        ticks += 1;
        return ticks % RideSand.STEPS == 0;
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
        base.settle(dt, contacts.Budget(budget, !in_flight.is_empty(), pending_slopes));
    }

    public void drain_contacts(Vector3 focus)
    {
        repair.apply_rows(this, focus);
        contacts.Drain(soil, focus);
    }
}
