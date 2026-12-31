using Godot;
using Slipcrest.Simulation.Multiplayer;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Network;

/// <summary>Host-authoritative pair protocol. Validate both poses before touching either rider.</summary>
public partial class RideCodec : RefCounted
{
    private const int Meta = 24, Clock = 36 + 2 * Meta, Header = Clock + 16;
    private static byte Signed(double value) => unchecked((byte)(sbyte)Round(Clamp(value, -1, 1) * 127, MidpointRounding.AwayFromZero));
    private static byte Unit(double value) => (byte)Round(Clamp(value, 0, 1) * 255, MidpointRounding.AwayFromZero);

    private static void WriteControls(Span<byte> data, GArray inputs, bool assist)
    {
        for (int i = 0; i < 5; i++) data[i] = Signed(inputs[i].AsDouble());
        data[5] = (byte)((inputs[5].AsBool() ? 1 : 0) | (assist ? 2 : 0) | (inputs.Count > 8 && inputs[8].AsBool() ? 4 : 0));
    }

    public static byte[] Sample(GArray inputs, bool assist)
    {
        byte[] data = new byte[InputTimeline.Bytes];
        WriteControls(data, inputs, assist);
        return data;
    }

    public static byte[] Request(GArray inputs, bool assist, int action, long serial, bool missing, long played)
    {
        byte[] data = new byte[16];
        WriteControls(data, inputs, assist);
        data[6] = (byte)action;
        data[7] = missing ? (byte)1 : (byte)0;
        WriteUInt32LittleEndian(data.AsSpan(8), (uint)serial);
        WriteUInt32LittleEndian(data.AsSpan(12), (uint)played);
        return data;
    }

    private static bool ValidInput(ReadOnlySpan<byte> packet) =>
        packet.Length >= InputTimeline.Bytes && packet[0] <= 127 && packet[1] <= 127 && packet[5] <= 7;

    internal static bool ValidControls(ReadOnlySpan<byte> data, int actions)
    {
        int n = data.Length;
        if (n < 16 || data[6] >= actions || data[7] > 1 || !ValidInput(data)) return false;
        if (n != 16)
        {
            const int stride = InputTimeline.Bytes;
            if (n < 20 + stride || n > 20 + InputTimeline.Window * stride ||
                (n - 20) % stride != 0 || ReadUInt32LittleEndian(data[16..]) < (n - 20) / stride) return false;
            for (int i = 20; i < n; i += stride)
                if (!ValidInput(data[i..])) return false;
        }
        return true;
    }

    public static GArray Controls(byte[] data, int actions) => ValidControls(data, actions) ? Decode(data) : new();

    public static GArray Decode(byte[] data)
    {
        var inputs = new GArray();
        if (data.Length < InputTimeline.Bytes) return inputs;
        for (int i = 0; i < 5; i++) inputs.Add(Max(-1, unchecked((sbyte)data[i]) / 127d));
        inputs.Add((data[5] & 1) != 0);
        inputs.Add(Vector2.Zero);
        inputs.Add(false);
        inputs.Add((data[5] & 4) != 0);
        return inputs;
    }

    // PackedByteArray.encode_half truncates toward zero. A direct Half cast
    // rounds to nearest and changes the bytes of older tow and crash frames.
    private static void PutHalf(Span<byte> dest, int offset, double value)
    {
        float f = (float)value;
        var h = (Half)f;
        if (Abs((float)h) > Abs(f)) h = f < 0 ? Half.BitIncrement(h) : Half.BitDecrement(h);
        WriteHalfLittleEndian(dest[offset..], h);
    }
    private static float GetHalf(ReadOnlySpan<byte> src, int offset) => (float)ReadHalfLittleEndian(src[offset..]);

    private static void Put(Span<byte> data, int offset, Vector3 v)
    {
        PutHalf(data, offset, v.X);
        PutHalf(data, offset + 2, v.Y);
        PutHalf(data, offset + 4, v.Z);
    }

    private static Vector3 Read(ReadOnlySpan<byte> data, int offset) =>
        new(GetHalf(data, offset), GetHalf(data, offset + 2), GetHalf(data, offset + 4));

    private static void Body(Span<byte> data, VehicleDynamics m)
    {
        data[0] = (byte)m.Gear;
        data[1] = (byte)((m.Bogged ? 1 : 0) | (m.Stunt switch { "Wheelie" => 2, "Stoppie" => 4, _ => 0 }));
        PutHalf(data, 2, m.Disabled);
        WriteSingleLittleEndian(data[4..], (float)m.Total);
        PutHalf(data, 8, m.BestAir);
        PutHalf(data, 10, m.DriftAngle());
        Put(data, 12, m.CrashVelocity);
        Put(data, 18, m.CrashSpin);
    }

    public static byte[] Snapshot(VehicleDynamics host, VehicleDynamics driver, Quaternion hostRotation, Quaternion driverRotation,
        uint schema, byte[] guest, long serial, int notice, int reason, long ack, long tick, RecoveryStrap? tow, Vector3 front, Vector3 rear)
    {
        int split = Header + PoseCodec.Bytes(host);
        var packet = new byte[split + PoseCodec.Bytes(driver)];
        var data = packet.AsSpan();
        guest.AsSpan(0, Min(10, guest.Length)).CopyTo(data);
        WriteUInt32LittleEndian(data[10..], (uint)serial);
        data[14] = (byte)notice;
        data[15] = (byte)reason;
        WriteUInt32LittleEndian(data[Clock..], (uint)ack);
        WriteUInt32LittleEndian(data[(Clock + 4)..], (uint)tick);
        data[Clock + 8] = Unit(driver.BogLevel);
        data[Clock + 9] = Unit(driver.Clutch);
        data[Clock + 10] = Unit(driver.SettledDemand);
        data[Clock + 11] = Unit(driver.Drift);
        data[Clock + 12] = Unit(driver.SlideControl);
        // Byte 13 is spare.
        data[Clock + 14] = (byte)((driver.RearBalance ? 1 : 0) | (driver.Flying ? 2 : 0));
        data[Clock + 15] = Unit(driver.TowLoad);
        if (tow != null)
        {
            Put(data, 16, front);
            Put(data, 22, rear);
            PutHalf(data, 28, tow.Resting);
            PutHalf(data, 30, tow.Pull);
            PutHalf(data, 32, tow.Tension);
        }
        Body(data[36..], host);
        Body(data[(36 + Meta)..], driver);
        PoseCodec.Write(host, schema | (uint)host.Kind, hostRotation, data[Header..split]);
        PoseCodec.Write(driver, schema | (uint)driver.Kind, driverRotation, data[split..]);
        PoseCodec.Wear(host, data[Header..split], (int)(tick / 5));
        PoseCodec.Wear(driver, data[split..], (int)(tick / 5));
        return packet;
    }

    private static bool ValidBody(ReadOnlySpan<byte> data) =>
        data[0] is >= 1 and <= 6 && data[1] <= 5 &&
        GetHalf(data, 2) is >= -.02f and <= (float)VehicleDynamics.LieTime + .01f && ReadSingleLittleEndian(data[4..]) is >= 0 and <= 1e9f &&
        Abs(GetHalf(data, 8)) <= 90 && Abs(GetHalf(data, 10)) <= 3.15 &&
        Read(data, 12).Length() <= 200 && Read(data, 18).Length() <= 150;

    private static void Restore(VehicleDynamics m, ReadOnlySpan<byte> data)
    {
        m.Gear = data[0];
        m.Bogged = (data[1] & 1) != 0;
        m.Stunt = (data[1] >> 1) switch { 1 => "Wheelie", 2 => "Stoppie", _ => "" };
        m.Disabled = GetHalf(data, 2);
        m.Total = ReadSingleLittleEndian(data[4..]);
        m.BestAir = GetHalf(data, 8);
        m.SlipAngle = GetHalf(data, 10);
        m.SlideControl = m.SlipAngle > 0 ? 1 : 0;
        m.CrashVelocity = Read(data, 12);
        m.CrashSpin = Read(data, 18);
        m.CrashYaw = Atan2(m.Orientation.Z.X, m.Orientation.Z.Z);
    }

    internal static bool ValidSnapshot(VehicleDynamics driver, VehicleDynamics host, SandSimulation local, SandSimulation remote,
        uint schema, ReadOnlySpan<byte> packet, double blend, int reasons, double maxForce)
    {
        int split = Header + PoseCodec.Bytes(host);
        if (packet.Length != split + PoseCodec.Bytes(driver) || packet[15] >= reasons) return false;
        ReadOnlySpan<byte> data = packet;
        double length = GetHalf(data, 28), pull = GetHalf(data, 30), tension = GetHalf(data, 32);
        if (!(length is >= 0 and <= 20 && pull >= 0 && pull <= maxForce && tension is >= 0 and <= 1 &&
            Read(data, 16).Length() <= 3 && Read(data, 22).Length() <= 3)) return false;
        return ValidBody(data[36..]) && ValidBody(data[(36 + Meta)..]) &&
            PoseCodec.ApplySpan(host, remote, schema | (uint)host.Kind, data[Header..split], blend, true) &&
            PoseCodec.ApplySpan(driver, local, schema | (uint)driver.Kind, data[split..], blend, true);
    }

    public static bool Apply(VehicleDynamics driver, VehicleDynamics host, SandSimulation local, SandSimulation remote,
        uint schema, byte[] packet, double blend, int reasons, double maxForce, RecoveryStrap strap, GArray pins)
    {
        if (!ValidSnapshot(driver, host, local, remote, schema, packet, blend, reasons, maxForce)) return false;
        ReadOnlySpan<byte> data = packet;
        int split = Header + PoseCodec.Bytes(host);
        double length = GetHalf(data, 28), pull = GetHalf(data, 30), tension = GetHalf(data, 32);
        var first = data[36..];
        var second = data[(36 + Meta)..];
        var a = data[Header..split];
        var b = data[split..];
        uint hostTag = schema | (uint)host.Kind, driverTag = schema | (uint)driver.Kind;
        PoseCodec.ApplySpan(host, remote, hostTag, a, blend, false);
        PoseCodec.ApplySpan(driver, local, driverTag, b, blend, false);
        Restore(host, first);
        Restore(driver, second);
        driver.Omega = driver.Rpm / (60 / Tau);
        driver.BogLevel = data[Clock + 8] / 255d;
        driver.Clutch = data[Clock + 9] / 255d;
        driver.SettledDemand = data[Clock + 10] / 255d;
        driver.Drift = data[Clock + 11] / 255d;
        driver.SlideControl = data[Clock + 12] / 255d;
        driver.RearBalance = (data[Clock + 14] & 1) != 0;
        driver.Flying = (data[Clock + 14] & 2) != 0;
        driver.TowLoad = data[Clock + 15] / 255d;
        if (driver.Parked) driver.Rest = driver.Position;
        if (length > 0)
        {
            pins[0] = Read(data, 22);
            pins[1] = Read(data, 16);
            strap.Resting = length;
            strap.Pull = pull;
            strap.Tension = tension;
        }
        return true;
    }
}
