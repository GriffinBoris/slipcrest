using Godot;
using System.Runtime.InteropServices;
using Slipcrest.Simulation.Multiplayer;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Simulation.MathEx;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;

namespace Slipcrest.Network;

// The two largest simultaneous poses with transport headers take 1010
// bytes of a 1024-byte datagram. Every field has a fixed word offset.
// All supported export targets store floats in little-endian order.
// A pose carries everything that one tick of a machine leaves to the next, so
// whoever receives it can ride on from there. What follows from the rest is
// worked out again.
public partial class PoseCodec : RefCounted
{
    private const int FirstControl = 18, RideTime = 8, Rut = 14;
    private const double Tolerance = 12;
    // Two looks of a tire that no force depends on share one word, 12 bits each.
    private const int Pair = 4096;
    private readonly record struct Channel<T>(float Min, float Max, Func<T, double> Read, Action<T, double> Write);

    private static readonly Channel<VehicleDynamics>[] Controls =
    [
        new(-1,1,v=>v.BarInput,(v,x)=>v.BarInput=x),
        new(-1,1,v=>v.Throttle,(v,x)=>v.Throttle=x),
        new(0,1,v=>v.Brake,(v,x)=>v.Brake=x),
        new(-1,1,v=>v.PitchInput,(v,x)=>v.PitchInput=x),
        new(-1,1,v=>v.LeanInput,(v,x)=>v.LeanInput=x),
        new(0,1,v=>v.Tuck,(v,x)=>v.Tuck=x),
        new(0,1,v=>v.Impact,(v,x)=>v.Impact=x),
        new(0,10400,v=>v.Rpm,(v,x)=>v.Rpm=x),
        new(0,1e7f,v=>v.RideTime,(v,x)=>v.RideTime=x),
        new(0,45,v=>v.Air,(v,x)=>v.Air=x),
        new(0,1,v=>v.Dug,(v,x)=>v.Dug=x),
        new(0,1,v=>v.Dust,(v,x)=>v.Dust=x),
        new(0,1.6f,v=>v.Work,(v,x)=>v.Work=x),
        new(-60000,60000,v=>v.Shaft,(v,x)=>v.Shaft=x),
        new(0,1536,v=>v.RutDepth,(v,x)=>v.RutDepth=x),
        new(0,1,v=>v.Drift,(v,x)=>v.Drift=x),
        new(0,1,v=>v.Clutch,(v,x)=>v.Clutch=x),
        new(0,1,v=>v.Boost,(v,x)=>v.Boost=x),
        new(0,.155f,v=>v.ShiftDelay,(v,x)=>v.ShiftDelay=x),
        new(0,1,v=>v.SurfacePulse,(v,x)=>v.SurfacePulse=x),
        new(0,1.5f,v=>v.SideLoad,(v,x)=>v.SideLoad=x)
    ];

    private static readonly Channel<Tire>[] Wheel =
    [
        new(-.26f,.35f,w=>w.compression,(w,x)=>w.compression=x),
        new(-Mathf.Pi,Mathf.Pi,w=>w.angle,(w,x)=>w.angle=x),
        new(-56,280,w=>w.speed,(w,x)=>w.speed=x),
        new(0,120000,w=>w.force,(w,x)=>w.force=x),
        new(-280,280,w=>w.shear,(w,x)=>w.shear=x),
        new(-200,200,w=>w.lateral_slip,(w,x)=>w.lateral_slip=x),
        new(0,.29f,w=>w.sink,(w,x)=>w.sink=x),
        new(0,1,w=>w.loose,(w,x)=>w.loose=x),
        new(0,1,w=>w.moisture,(w,x)=>w.moisture=x),
        new(0,1.5f,w=>w.caught,(w,x)=>w.caught=x),
        new(-40,40,w=>w.hop,(w,x)=>w.hop=x),
        new(0,Pair*Pair-1,w=>Round(w.grit*(Pair-1))+Pair*Round(w.strike*(Pair-1)),
            (w,x)=>(w.grit,w.strike)=(x%Pair/(Pair-1),Floor(x/Pair)/(Pair-1)))
    ];

    private static int FirstWheel => FirstControl + Controls.Length;
    private static int WheelStride => 6 + Wheel.Length;
    public static int Bytes(VehicleDynamics body) => 4 * (FirstWheel + WheelStride * body.Wheels.Length);

    private static Vector3 Read(ReadOnlySpan<float> data, int i) => new(data[i], data[i + 1], data[i + 2]);
    private static void Put(Span<float> data, int i, Vector3 v)
    {
        data[i] = v.X;
        data[i + 1] = v.Y;
        data[i + 2] = v.Z;
    }

    internal static Vector3 Halves(ReadOnlySpan<byte> data, int at) => new((float)ReadHalfLittleEndian(data[at..]),
        (float)ReadHalfLittleEndian(data[(at + 2)..]), (float)ReadHalfLittleEndian(data[(at + 4)..]));
    internal static void Halves(Span<byte> data, int at, Vector3 v)
    {
        for (int i = 0; i < 3; ++i) SweepStream.HalfAt(data, at + 2 * i, v[i]);
    }

    private static bool Valid<T>(Channel<T>[] fields, ReadOnlySpan<float> data)
    {
        for (int i = 0; i < fields.Length; ++i)
            if (data[i] < fields[i].Min || data[i] > fields[i].Max) return false;
        return true;
    }

    public static byte[] Encode(VehicleDynamics v, uint schema, Quaternion rotation)
    {
        byte[] data = new byte[Bytes(v)];
        Write(v, schema, rotation, data);
        return data;
    }

    internal static void Write(VehicleDynamics v, uint schema, Quaternion rotation, Span<byte> data)
    {
        var f = MemoryMarshal.Cast<byte, float>(data);
        WriteUInt32LittleEndian(data, schema);
        int flags = (v.Grounded ? 1 : 0) | (v.Parked ? 2 : 0)
            | (v.Digging ? 4 : 0) | (v.ClutchPressed ? 8 : 0);
        Put(f, 2, v.Position);
        f[5] = rotation.X;
        f[6] = rotation.Y;
        f[7] = rotation.Z;
        f[8] = rotation.W;
        Put(f, 9, v.Velocity);
        Put(f, 12, v.Spin);
        Put(f, 15, v.Surface);
        for (int i = 0; i < Controls.Length; ++i) f[FirstControl + i] = (float)Controls[i].Read(v);
        for (int i = 0; i < v.Wheels.Length; ++i)
        {
            int at = FirstWheel + WheelStride * i;
            var w = v.Wheels[i];
            if (w.contact)
            {
                flags |= 16 << i;
                Put(f, at, w.hit);
            }
            Halves(data, 4 * at + 12, w.roost);
            Halves(data, 4 * at + 18, w.stand);
            for (int j = 0; j < Wheel.Length; ++j) f[at + 6 + j] = (float)Wheel[j].Read(w);
        }
        data[4] = (byte)flags;
        data[5] = (byte)(v.Gear | (v.Flying ? 8 : 0));
    }

    // Two formerly reserved bytes rotate through the slow channels. Even
    // two four-wheel bodies still fit the pair datagram.
    internal static void Wear(VehicleDynamics v, Span<byte> pose, int sequence)
    {
        int page = sequence % (3 + v.Wheels.Length);
        static int Unit(double x) => (int)Round(Clamp(x, 0, 1) * 63);
        int bits;
        if (page == 0) bits = Unit(v.Mud) | Unit(v.Damp) << 6;
        else if (page == 1) bits = Unit(v.Rinse) | Unit(v.Damage) << 6 | (v.Limp ? 4096 : 0);
        else if (page == 2) bits = Unit(v.Tide / 4) | Unit(v.Soak / 4) << 6;
        else
        {
            var w = v.Wheels[page - 3];
            bits = Unit(w.bend) | Unit(w.tread_loss) << 6 | (w.failure ? 4096 : 0);
        }
        WriteUInt16LittleEndian(pose[6..], (ushort)(bits | (page + 1) << 13));
    }

    private static void RestoreWear(VehicleDynamics v, int bits)
    {
        int page = bits >> 13;
        double a = (bits & 63) / 63d, b = ((bits >> 6) & 63) / 63d;
        bool failed = (bits & 4096) != 0;
        if (page == 1) (v.Mud, v.Damp) = (a, b);
        else if (page == 2) (v.Rinse, v.Damage, v.Limp) = (a, b, failed);
        else if (page == 3) (v.Tide, v.Soak) = (a * 4, b * 4);
        else if (page >= 4)
        {
            var w = v.Wheels[page - 4];
            (w.bend, w.tread_loss, w.failure) = (a, b, failed);
        }
    }

    public static bool Apply(VehicleDynamics v, SandSimulation sand, uint schema, byte[] data, double blend, bool checkOnly) =>
        ApplySpan(v, sand, schema, data, blend, checkOnly);

    internal static bool ApplySpan(VehicleDynamics v, SandSimulation sand, uint schema, ReadOnlySpan<byte> data, double blend, bool checkOnly)
    {
        if (data.Length != Bytes(v) || ReadUInt32LittleEndian(data) != schema || !(blend >= 0 && blend <= 1)) return false;
        int flags = data[4], gear = data[5] & 7, count = v.Wheels.Length;
        int wear = ReadUInt16LittleEndian(data[6..]);
        if (data[5] > 15 || gear is < 1 or > 6 || (wear >> 13) > count + 3 || flags >= (16 << count) || (flags >= 16 && (flags & 3) != 1)) return false;
        ReadOnlySpan<float> f = MemoryMarshal.Cast<byte, float>(data);
        foreach (float word in f[2..]) if (!float.IsFinite(word)) return false;
        var p = Read(f, 2);
        var q = new Quaternion(f[5], f[6], f[7], f[8]);
        var velocity = Read(f, 9);
        var spin = Read(f, 12);
        // The sum of the normals under the wheels.
        var surface = Read(f, 15);
        if (Abs(p.X) > 32768 || Abs(p.Z) > 32768 || Abs(p.Y) > 768 || Abs(q.LengthSquared() - 1) > .001
            || velocity.Length() > 130 || spin.Length() > 50 || surface.Length() > 4.01 || !Valid(Controls, f[FirstControl..])) return false;
        double clearance = p.Y - sand.Base(p.X, p.Z, p.Y);
        if (clearance > 384 || (clearance < -Tolerance && p.Y < sand.Height(p.X, p.Z, p.Y) - Tolerance)) return false;
        double rut = f[FirstControl + Rut];
        bool depthOk = rut <= Tolerance;
        q = q.Normalized();
        var basis = new Basis(q);
        double weight = v.Mass * 9.81 / count;
        for (int i = 0; i < count; ++i)
        {
            var w = v.Wheels[i];
            int at = FirstWheel + i * WheelStride;
            var fields = f[at..];
            var h = Read(fields, 0);
            Vector3 roost = Halves(data, 4 * at + 12), stand = Halves(data, 4 * at + 18);
            if (!Valid(Wheel, fields[6..]) || !(roost.Length() <= 40 && stand.Length() <= .501) || fields[6] < -w.sag - .0001
                || fields[6] > w.travel + .0001 || fields[8] > VehicleDynamics.Fastest / w.radius + .001
                || fields[8] < -VehicleDynamics.Backwards / w.radius - .001
                || fields[9] > 25 * weight + .1 || fields[12] > w.radius * VehicleDynamics.Swallow + .0001) return false;
            if ((flags & (16 << i)) != 0)
            {
                // A contact precedes the pose by one physics tick. A deep
                // trench must also exist on the receiving player's surface.
                var hub = p + basis * (w.anchor + Vector3.Up * fields[6]);
                if (h.DistanceTo(hub) > 2.25) return false;
                if (Abs(h.Y - sand.Base(h.X, h.Z, hub.Y)) > Tolerance && Abs(h.Y - sand.Height(h.X, h.Z, hub.Y)) > Tolerance) return false;
                if (!depthOk && !w.front) depthOk = rut <= -sand.Offset(h.X, h.Z, hub.Y) + 2.25;
            }
            else if (h != Vector3.Zero || fields[9] != 0 || roost != Vector3.Zero || stand != Vector3.Zero) return false;
        }
        if (!depthOk || checkOnly) return depthOk;

        RestoreWear(v, wear);
        // Commit atomically once every wheel is valid. Poses never stamp sand.
        bool reset = v.Position.DistanceTo(p) > 8;
        double t = reset ? 1 : blend;
        v.Position = t == 1 ? p : v.Position.Lerp(p, (float)t);
        v.Orientation = t == 1 ? basis : new Basis(v.Orientation.GetRotationQuaternion().Slerp(q, (float)t).Normalized());
        v.Velocity = velocity;
        v.Spin = spin;
        v.Surface = surface;
        v.Gear = gear;
        v.Flying = data[5] > 7;
        v.Grounded = (flags & 1) != 0;
        v.Parked = (flags & 2) != 0;
        v.Digging = (flags & 4) != 0;
        v.ClutchPressed = (flags & 8) != 0;
        v.Contacts = System.Numerics.BitOperations.PopCount((uint)flags >> 4);
        if (v.Parked) v.Rest = v.Position;
        for (int i = 0; i < Controls.Length; ++i)
        {
            double value = f[FirstControl + i];
            ref readonly var field = ref Controls[i];
            field.Write(v, i == RideTime ? value : Mix(field.Read(v), value, t));
        }
        v.Omega = v.Rpm / VehicleDynamics.RpmPerRad;
        v.Observe();
        for (int i = 0; i < count; ++i)
        {
            var w = v.Wheels[i];
            int at = FirstWheel + i * WheelStride;
            var fields = f[at..];
            var hit = Read(fields, 0);
            bool old = w.contact && !reset;
            w.contact = (flags & (16 << i)) != 0;
            w.hit = old && w.contact && t < 1 ? w.hit.Lerp(hit, (float)t) : hit;
            w.roost = Halves(data, 4 * at + 12);
            w.stand = Halves(data, 4 * at + 18);
            w.steer = (w.front ? v.Steer : 0) + .042 * w.bend * Sign(v.Kind == 0 ? w.anchor.Z : w.anchor.X);
            double angle = w.angle, compression = w.compression;
            for (int j = 0; j < Wheel.Length; ++j) Wheel[j].Write(w, fields[6 + j]);
            w.slip = w.contact ? Abs(w.shear) + 1.27 * Abs(w.lateral_slip) : 0;
            w.previous = hit;
            if (t >= 1) continue;
            w.compression = Mix(compression, w.compression, t);
            w.angle = Mathf.Wrap(Mathf.LerpAngle(angle, w.angle, t), -PI, PI);
        }
        return true;
    }
}
