using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Rendering.Effects;

/// <summary>What the tires of one machine throw: a sheet of loose soil from every
/// tread, the clods that leave with it, and the dust that stays in the air. Looks
/// only. SandSimulation alone moves soil.</summary>
public partial class WheelSpray : Node3D
{
    private readonly RandomNumberGenerator _rng = new();
    private readonly Vector3?[] _contact = new Vector3?[4];
    private readonly Vector3[] _origin = new Vector3[4], _kick = new Vector3[Streams];
    private readonly double[] _amount = new double[4];
    private readonly Cut[] _cut = new Cut[4];
    private readonly Spoil[] _soil = new Spoil[4];
    private readonly Color[] _colour = new Color[4];
    private double _streamScale = 1, _clock;
    private int _revision = -1;
    private Vector3 _previous;
    private ShaderMaterial? _shade;
    public SprayBatch Sheets { get; } = new(Capacity, null, null);
    public SprayBatch Lumps { get; } = new(Capacity, null, Material("lump", -1));
    public SprayBatch Water { get; } = new(Capacity, null, Material("splash", Order + 3));
    /// <summary>The crown and the column of a fall, which carry more single drops.</summary>
    public SprayBatch Falls { get; }
    public SprayBatch Clods { get; } = new(ClodCount, null, Material("clod", -1));
    public SprayBatch Dust { get; } = SprayBatch.Clouds(DustCount);

    internal static ShaderMaterial Material(string name, int priority) =>
        new() { Shader = GD.Load<Shader>($"res://shaders/{name}.gdshader"), RenderPriority = priority };

    public WheelSpray()
    {
        Falls = new(_crown.Length, null, Water.MaterialOverride);
        foreach (var batch in new[] { Sheets, Lumps, Clods, Dust, Water, Falls }) AddChild(batch);
    }

    public override void _Ready()
    {
        Detail(false);
        var shade = Sheets.Shade("res://shaders/roost_shadow.gdshader");
        _shade = (ShaderMaterial)shade.MaterialOverride;
        AddChild(shade);
        AddChild(Dust.Shade("res://shaders/dust_shadow.gdshader"));
    }

    /// <summary>The lighter picture has fewer slices in a sheet and fewer pieces in a
    /// clod. Which ground it is still shows.</summary>
    public void Detail(bool reduced)
    {
        var sheet = SheetMesh(reduced);
        if (Sheets.Multimesh.Mesh == sheet) return;
        Sheets.Multimesh.Mesh = sheet;
        Lumps.Multimesh.Mesh = PieceMesh(reduced);
        Water.Multimesh.Mesh = SplashMesh(false, reduced);
        Falls.Multimesh.Mesh = SplashMesh(true, reduced);
        Clods.Multimesh.Mesh = ClodMesh(reduced);
    }

    public void DistanceBudget(double distance, int rank, bool lean)
    {
        _streamScale = (1 - .82 * Smooth(14, 106, distance)) / (1 + .43 * Max(0, rank - 1));
        Detail(lean || rank > 0 || distance > 24);
    }

    private void Reset(Vector3 at, SandSimulation sand, int revision)
    {
        _rng.Seed = (ulong)sand.WindSeed ^ (uint)GD.Hash(at);
        _revision = revision;
        _path = _pending = _clock = 0;
        _head = _clods = 0;
        _hole = _surge = _fell = _due = 0;
        _dive = default;
        _trail = Bursts;
        foreach (var list in new[] { _contact, (Array)_kick, _count, _throws, _splash, _hold, _scrape, _puffs, _crumbs, _crown, _burst }) Array.Clear(list);
        foreach (var batch in new[] { Sheets, Lumps, Clods, Dust, Water, Falls })
        {
            batch.Clear();
            batch.Draw();
        }
    }

    public void Sync(VehicleDynamics m, SandSimulation sand, int revision, double dt, bool fresh)
    {
        if (revision != _revision || m.Position.DistanceSquaredTo(_previous) > 400) Reset(m.Position, sand, revision);
        _previous = m.Position;
        if (dt <= 0) return;
        _clock += dt;
        for (int i = 0; i < _hold.Length; i++) _hold[i] = Max(0, _hold[i] - dt);
        if (fresh && m.Scraping && m.Scrub.LengthSquared() > 1)
            Scrape(1, m.BodyContact, m.Disabled > VehicleDynamics.LieTime - .095 ? m.CrashVelocity : m.Scrub, dt);
        double pickup = fresh && m.Disabled <= 0 ? LoadedWheels(m, sand) : 0;
        if (!fresh || m.Disabled > 0)
        {
            Array.Clear(_contact);
            Array.Clear(_splash);
            _dive = default;
        }
        for (int i = 0; i < _splash.Length; i++) Part(m, i, dt);
        Crown(dt);
        for (int i = 0; i < 4; i++) Release(m, i, dt);
        EmitDust(m, dt, pickup);
        DrawSheets(sand, dt);
        DrawClods(sand, dt);
        DrawDust(sand, dt);
    }

    internal void Capture(SpraySnapshot snapshot)
    {
        snapshot.Lay = _lay;
        Sheets.Save(snapshot.Sheets);
        Lumps.Save(snapshot.Lumps);
        Water.Save(snapshot.Water);
        Falls.Save(snapshot.Falls);
        Clods.Save(snapshot.Clods);
        Dust.Save(snapshot.Dust);
    }

    internal void Display(SpraySnapshot snapshot)
    {
        Aim(snapshot.Lay);
        Sheets.Show(snapshot.Sheets);
        Lumps.Show(snapshot.Lumps);
        Water.Show(snapshot.Water);
        Falls.Show(snapshot.Falls);
        Clods.Show(snapshot.Clods);
        Dust.Show(snapshot.Dust);
    }
}
