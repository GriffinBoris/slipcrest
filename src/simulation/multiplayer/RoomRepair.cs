#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Buffers.Binary;
using Slipcrest.Simulation.Multiplayer;

namespace Slipcrest.Runtime;

public partial class RoomRepair : RefCounted
{
    public const int CODE = 0xd3;
    public const int SIZE = 450;
    public const int BLOCK = 32;
    public const double STEP = BLOCK * Sand.PITCH;
    public PatchRepair patches = new PatchRepair();
    public int source
    {
        get => patches.Source;
    }
    public Vector2I origin
    {
        get => patches.Origin;
    }
    public Image change
    {
        get => patches.Change;
    }

    public void touch(Vector2 at, double time)
    {
        patches.Touch(at, time);
    }

    public byte[] extend(RoomRide session, byte[] @out)
    {
        RoomLink room = session.room;
        if (!patches.Active || session.peers.Count == 0 || room.seats.Count == 0 || room.you != new GArray(room.seats.Keys).Min().AsInt32())
        {
            return @out;
        }
        RoomSand bed = session.ground;
        GArray ids = new GArray(session.peers.Keys);
        Vector3 target = session.peers[ids[(int)(patches.Sequence % ids.Count)].AsInt32()].As<RoomRider>().model.p;
        byte[] packet = patches.Extend(@out, bed.tiles, bed.packing, target, bed.clock, (uint)FriendPose.MAGIC, (byte)CODE);
        return packet.Length == 0 ? @out : packet;
    }

    public void receive(RideGame g, int id, byte[] data)
    {
        RoomLink room = ((RoomRide)g.session).room;
        if (data.Length != SIZE || data[49] != CODE || room.seats.Count == 0 || id != new GArray(room.seats.Keys).Min().AsInt32() || id == room.you)
        {
            return;
        }
        if (BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(50)) != FriendPose.MAGIC)
        {
            return;
        }
        Vector2I square = new Vector2I((int)BinaryPrimitives.ReadInt16LittleEndian(data.AsSpan(42)), (int)BinaryPrimitives.ReadInt16LittleEndian(data.AsSpan(44)));
        if (!g.inside_area(((Vector2)square + new Vector2(.5f, .5f)) * (float)STEP))
        {
            return;
        }
        Sand bed = g.sand;
        patches.Receive(data, id, g.riders[0].As<Machine>().p, bed.clock, bed.tiles, bed.packing);
    }

    public void check_roster(GDict seats)
    {
        if (source != 0 && !seats.ContainsKey(source))
        {
            patches.ForgetSource();
        }
    }

    public void apply_rows(RoomSand bed, Vector3 focus)
    {
        if (change == null)
        {
            return;
        }
        Vector2I key = new Vector2I(origin.X >> 7, origin.Y >> 7);
        if (patches.Ready(focus, bed.tiles.ContainsKey(key)))
        {
            patches.ApplyRows(bed.get_tile(key), bed.packing[key].As<Image>());
        }
    }
}
