#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using System.Buffers.Binary;
using Slipcrest.Network;

namespace Slipcrest.Runtime;

public partial class RideState : RefCounted
{
    public static readonly GArray ACTIONS = new GArray { "", "attach", "release", "reset", "restart", "shift_up", "shift_down" };
    public static readonly GArray MESSAGES = new GArray
    {
        "",
        "Tow strap attached  •  Ease onto the throttle",
        "Tow strap released",
        "Recover both vehicles first",
        "Land both vehicles to attach",
        "Move within 30 ft to attach",
        "Slow both vehicles below 3 mph",
        "Leave a little space between vehicles",
        "Tow strap snapped  •  Reconnect at rest",
        "Tow strap snapped  •  Pull more gently",
        "Tow strap released after crash",
        "Wait for the other rider to resume"
    };
    public const int META = 24;
    public const int CLOCK = 36 + 2 * META;
    public const int HEADER = CLOCK + 16;
    public static readonly GArray REST = new GArray { 0.0, 0.0, 0.0, 0.0, 0.0, false };

    public static byte[] sample(GArray inputs, bool assist)
    {
        return RideCodec.Sample(inputs, assist);
    }

    public static byte[] request(GArray inputs, bool assist, int action, int serial, SandStream soil)
    {
        return RideCodec.Request(inputs, assist, action, serial, soil.missing, soil.played);
    }

    public static GArray controls(byte[] packet)
    {
        return RideCodec.Controls(packet, ACTIONS.Count);
    }

    public static GArray decode_sample(byte[] packet)
    {
        return RideCodec.Decode(packet);
    }

    public static byte[] snapshot(GArray pair, Tow tow, byte[] guest, int serial, int notice, int reason) => snapshot(pair, tow, guest, serial, notice, reason, 0);
    public static byte[] snapshot(GArray pair, Tow tow, byte[] guest, int serial, int notice, int reason, int ack) => snapshot(pair, tow, guest, serial, notice, reason, ack, 0);
    public static byte[] snapshot(GArray pair, Tow tow, byte[] guest, int serial, int notice, int reason, int ack, int tick)
    {
        Machine host = pair[0].As<Machine>();
        Machine driver = pair[1].As<Machine>();
        if (!FriendPose.valid_basis(host.basis) || !FriendPose.valid_basis(driver.basis))
        {
            return Array.Empty<byte>();
        }
        return RideCodec.Snapshot(host.physics, driver.physics, host.basis.GetRotationQuaternion(), driver.basis.GetRotationQuaternion(), (uint)FriendPose.MAGIC, guest, serial, notice, reason, ack, tick, tow.attached ? tow.strap : null, tow.pins[0].AsVector3(), tow.pins[1].AsVector3());
    }

    public static bool apply(GArray pair, Tow tow, byte[] data, double blend)
    {
        // Network order is host first. Local view slots are driver first.
        Machine driver = pair[0].As<Machine>();
        Machine host = pair[1].As<Machine>();
        if (!RideCodec.Apply(driver.physics, host.physics, driver.sand.soil, host.sand.soil, (uint)FriendPose.MAGIC, data, blend, MESSAGES.Count, Tow.MAX_FORCE, tow.strap, tow.pins))
        {
            return false;
        }
        if ((double)BinaryPrimitives.ReadHalfLittleEndian(data.AsSpan(28)) > 0.0)
        {
            tow.attached = true;
            tow.pair = pair.Duplicate();
        }
        else if (tow.attached)
        {
            tow.release();
        }
        return true;
    }
}
