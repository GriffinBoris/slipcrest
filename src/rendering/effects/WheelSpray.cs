using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Rendering.Effects.SpraySnapshot;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Rendering.Effects;

/// <summary>Cosmetic grains and dust. Only SandSimulation moves soil.</summary>
public partial class WheelSpray : MultiMeshInstance3D
{
    private const int DustCount = 296, Capacity = 940, Grains = 48;
    private static ArrayMesh? _full, _lean;
    private readonly RandomNumberGenerator _rng = new();
    private readonly Vector3?[] _contact = new Vector3?[4];
    private readonly Vector3[] _origin = new Vector3[4];
    private readonly double[] _thrust = new double[4], _sideways = new double[4];
    private double _streamScale = 1, _loam, _frontShare, _jetFraction, _pending, _budget, _lifetime;
    private int _limit = Capacity, _revision = -1, _head;
    private Vector3 _previous;
    private readonly Packet[] _packets = new Packet[Capacity];
    private readonly bool[] _skipped = new bool[Capacity];
    private readonly SprayBuffer _clouds = new();
    public MultiMesh GritMesh { get; } = new();
    public int Active { get; private set; }

    private static ArrayMesh Cluster(int grains)
    {
        ReadOnlySpan<int> corners = [0, 1, 2, 0, 2, 3];
        var vertices = new Vector3[4 * grains];
        var indices = new int[6 * grains];
        for (int i = 0; i < grains; i++)
        {
            vertices[i * 4] = new(-1, -1, i);
            vertices[i * 4 + 1] = new(1, -1, i);
            vertices[i * 4 + 2] = new(1, 1, i);
            vertices[i * 4 + 3] = new(-1, 1, i);
            for (int j = 0; j < 6; j++) indices[i * 6 + j] = i * 4 + corners[j];
        }
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = vertices;
        arrays[(int)Mesh.ArrayType.Index] = indices;
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        mesh.SurfaceSetMaterial(0, new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/grit.gdshader"), RenderPriority = 1 });
        return mesh;
    }

    private static Aabb Bounds => new(Vector3.One * -50000, Vector3.One * 100000);
    public static MultiMeshInstance3D ShadowCloud(MultiMesh batch) => new()
    {
        Multimesh = batch,
        CustomAabb = Bounds,
        CastShadow = ShadowCastingSetting.ShadowsOnly,
        MaterialOverride = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/dust_shadow.gdshader") }
    };

    public override void _Ready()
    {
        CastShadow = ShadowCastingSetting.Off;
        CustomAabb = Bounds;
        Multimesh = new MultiMesh
        {
            TransformFormat = MultiMesh.TransformFormatEnum.Transform3D,
            UseCustomData = true,
            Mesh = new QuadMesh(),
            InstanceCount = DustCount,
            VisibleInstanceCount = 0
        };
        MaterialOverride = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/plume.gdshader") };
        GritMesh.TransformFormat = MultiMesh.TransformFormatEnum.Transform3D;
        GritMesh.UseColors = GritMesh.UseCustomData = true;
        GritMesh.InstanceCount = Capacity;
        GritMesh.VisibleInstanceCount = 0;
        Detail(false);
        AddChild(new MultiMeshInstance3D { Multimesh = GritMesh, CustomAabb = Bounds, CastShadow = ShadowCastingSetting.Off });
        AddChild(ShadowCloud(Multimesh));
        for (int i = 0; i < Capacity; i++)
            _buffer[i * Stride] = _buffer[i * Stride + 5] = _buffer[i * Stride + 10] = 1;
    }

    public void Detail(bool reduced)
    {
        var shape = reduced ? (_lean ??= Cluster(16)) : (_full ??= Cluster(Grains));
        if (GritMesh.Mesh != shape) GritMesh.Mesh = shape;
    }

    public void DistanceBudget(double distance, int rank, bool lean)
    {
        _streamScale = (1 - .82 * Smooth(14, 106, distance)) / (1 + .43 * Max(0, rank - 1));
        _limit = Max(66, (int)Round(Capacity * _streamScale, MidpointRounding.AwayFromZero));
        Detail(lean || rank > 0 || distance > 24);
    }

    private void Reset(Vector3 at, SandSimulation sand, int revision)
    {
        _rng.Seed = (ulong)sand.WindSeed ^ (uint)GD.Hash(at);
        _revision = revision;
        _budget = _pending = _jetFraction = _path = 0;
        _head = Active = 0;
        _trail = Bursts;
        Array.Clear(_contact);
        Array.Clear(_hold);
        Array.Clear(_scrape);
        Array.Clear(_puffs);
        _clouds.Clear();
        Multimesh.VisibleInstanceCount = GritMesh.VisibleInstanceCount = 0;
    }

    public void Sync(VehicleDynamics m, SandSimulation sand, int revision, double dt, bool fresh)
    {
        if (revision != _revision || m.Position.DistanceSquaredTo(_previous) > 400) Reset(m.Position, sand, revision);
        _previous = m.Position;
        if (dt <= 0) return;
        for (int i = 0; i < _hold.Length; i++) _hold[i] = Max(0, _hold[i] - dt);
        if (fresh && m.Scraping && m.Scrub.LengthSquared() > 1)
            Scrape(1, m.BodyContact, m.Disabled > VehicleDynamics.LieTime - .095 ? m.CrashVelocity : m.Scrub, dt);
        _loam = SprayBuffer.Loam(m.Position);
        double intensity = Clamp(m.Velocity.Length() * .018 + m.Skid * .066 + .41 * m.Work, 0, 1);
        double pickup = fresh ? LoadedWheels(m, sand) : 0;
        if (!fresh) Array.Clear(_contact);
        double roost = pickup;
        foreach (var tire in m.Wheels)
            if (tire.contact) roost = Max(roost, tire.strike);
        intensity = Max(intensity, roost);
        bool emit = fresh && m.Grounded && m.Disabled <= 0 && intensity > .055;
        Spray(m, sand, dt, emit ? intensity : 0, roost);
        if (emit) EmitDust(m, dt, pickup, intensity, roost);
        DrawDust(sand, dt);
    }

    // MultiMesh uses three rows of four floats, then RGBA and custom data.
    // Keep the identity basis in the buffer across frames and replay seeks.
    private const int Stride = 20;
    private readonly float[] _buffer = new float[Capacity * Stride];
    private void Draw(ReadOnlySpan<Packet> packets, double lifetime)
    {
        for (int i = 0; i < packets.Length; i++)
        {
            ref readonly var p = ref packets[i];
            int k = i * Stride;
            _buffer[k + 3] = p.Position.X;
            _buffer[k + 7] = p.Position.Y;
            _buffer[k + 11] = p.Position.Z;
            _buffer[k + 12] = p.Size * .19f;
            _buffer[k + 13] = p.Moisture;
            _buffer[k + 14] = (float)((p.Size * 37.71) % 1) + (p.Water ? 1 : 0);
            _buffer[k + 15] = (float)(1 - Smooth(lifetime - .21, lifetime, p.Age));
            _buffer[k + 16] = p.Velocity.X;
            _buffer[k + 17] = p.Velocity.Y;
            _buffer[k + 18] = p.Velocity.Z;
            _buffer[k + 19] = p.Age;
        }
        if (packets.Length > 0) GritMesh.Buffer = _buffer;
        GritMesh.VisibleInstanceCount = packets.Length;
    }

    internal void Capture(SpraySnapshot snapshot)
    {
        if (snapshot.Packets.Length < Active)
            snapshot.Packets = new Packet[Min(Capacity, (Active + 63) & ~63)];
        _packets.AsSpan(0, Active).CopyTo(snapshot.Packets);
        snapshot.Count = Active;
        snapshot.Dust.CopyFrom(_clouds);
        snapshot.Lifetime = _lifetime;
    }

    internal void Display(SpraySnapshot snapshot)
    {
        snapshot.Dust.draw(Multimesh);
        Draw(snapshot.Packets.AsSpan(0, snapshot.Count), snapshot.Lifetime);
    }
}
