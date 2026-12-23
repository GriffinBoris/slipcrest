using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Gameplay;

/// <summary>One encounter per local rider. Only the locked trajectory is replicated.</summary>
public partial class Sandworm : RefCounted
{
    internal const double Track = -4.8, Lock = -1.1, Bite = 1.8, End = 5.35, Span = 46;
    private const uint Magic = 0x315752ff;
    private const int Size = 316;
    public static double TrackingTime() => Track;
    public static double LockTime() => Lock;
    public static double BiteTime() => Bite;
    public static double EndTime() => End;
    public static bool IsFrame(int length, long tag) => length == Size && tag == Magic;
    public double Age { get; set; } = -7;
    public Vector3 Start { get; private set; }
    public Vector3 Strike { get; private set; }
    public double Scale { get; private set; } = 1;
    public double Side { get; set; } = 1;
    public bool Caught { get; private set; }
    public RandomNumberGenerator Rng { get; } = new();
    private Vector3 _lead;

    public Sandworm() => Rng.Randomize();

    public void Reset(double delay)
    {
        Age = Track - delay;
        Caught = false;
        _lead = default;
    }

    // Continue on the tangent below the surface to keep the buried tail
    // from stretching as successive plates enter and leave the arc.
    internal static Vector3 Path(Vector3 a, Vector3 b, double size, double u)
    {
        double f = Clamp(u, 0, 1);
        double rise = f * (1 - f) + (u - f) * (1 - 2 * f);
        return a.Lerp(b, (float)u) + Vector3.Up * (float)size * (float)(1.75 + 63 * rise);
    }

    internal static Vector3 Tangent(Vector3 a, Vector3 b, double size, double u) =>
        b - a + Vector3.Up * (float)size * 63 * (float)(1 - 2 * Clamp(u, 0, 1));

    private void Aim(VehicleDynamics body, SandSimulation sand, double dt)
    {
        var v = new Vector3(body.Velocity.X, 0, body.Velocity.Z).LimitLength(55);
        _lead = _lead.Lerp(v, (float)(1 - Exp(-dt * 4.5)));
        var nose = body.Orientation.Z;
        var heading = new Vector3(nose.X, 0, nose.Z).Normalized();
        if (heading.IsZeroApprox()) heading = Vector3.Back;
        if (_lead.Length() > 3) heading = _lead.Normalized();
        var flank = Vector3.Up.Cross(heading);
        var at = body.Position + _lead * (float)(Bite - Lock);
        at.Y = (float)sand.Height(at.X, at.Z);
        Strike = at;
        var start = at + (heading * .84f + flank * .543f * (float)Side) * (float)Span;
        start.Y = (float)Clamp(sand.Height(start.X, start.Z), at.Y - 14, at.Y + 14);
        Start = start;
    }

    public bool Tick(VehicleDynamics body, SandSimulation sand, double dt)
    {
        if (body.Disabled > 0 && Age < 0)
        {
            Reset(5);
            return false;
        }
        if (Age < Track)
        {
            double noise = Clamp(body.Work * .48 + Abs(body.Throttle) * .52, 0, 1);
            Age += dt * (.82 + 1.18 * noise);
            if (Age < Track) return false;
            Side = -Side;
            Scale = Rng.RandfRange(.9f, 1.16f);
            _lead = new(body.Velocity.X, 0, body.Velocity.Z);
        }
        else Age += dt;
        if (Age < Lock) Aim(body, sand, dt);
        else if (Age > End) Reset(Rng.RandfRange(13, 24));
        else if (Age > Bite - .31 && Age < Bite + .16 && !Caught && body.Disabled <= 0)
        {
            var center = Path(Start, Strike, Scale, Age / Bite);
            if (center.DistanceSquaredTo(body.Position) < Pow(5.3 * Scale, 2))
            {
                Caught = true;
                body.Breach((Strike - Start).Normalized());
                return true;
            }
        }
        return false;
    }

    public GArray Snapshot() => Age < Track || Age > End ? new() : new() { Age, Start, Strike, Scale };

    public byte[] Encode()
    {
        byte[] data = new byte[Size];
        WriteUInt32LittleEndian(data, Magic);
        WriteSingleLittleEndian(data.AsSpan(4), (float)Age);
        if (Age < Track) return data;
        WriteSingleLittleEndian(data.AsSpan(8), (float)Scale);
        for (int i = 0; i < 3; ++i)
        {
            WriteSingleLittleEndian(data.AsSpan(12 + i * 4), Start[i]);
            WriteSingleLittleEndian(data.AsSpan(24 + i * 4), Strike[i]);
        }
        return data;
    }

    public static GArray Decode(byte[] data, Vector3 origin)
    {
        if (data.Length != Size || ReadUInt32LittleEndian(data) != Magic) return new();
        float Read(int offset) => ReadSingleLittleEndian(data.AsSpan(offset));
        double t = Read(4), size = Read(8);
        if (!(t >= Track && t <= End && size >= .85 && size <= 1.2)) return new();
        var a = new Vector3(Read(12), Read(16), Read(20));
        var b = new Vector3(Read(24), Read(28), Read(32));
        if (!a.IsFinite() || !b.IsFinite() || b.DistanceTo(origin) > 500) return new();
        double length = new Vector2(a.X - b.X, a.Z - b.Z).Length();
        if (Abs(length - Span) > 1 || Abs(a.Y - b.Y) > 15) return new();
        return new() { t, a, b, size };
    }
}
