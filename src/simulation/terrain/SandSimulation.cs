using Godot;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Simulation.Terrain;

/// <summary>One ordered solver per world, shared by local play and packet replay.</summary>
public partial class SandSimulation : RefCounted
{
    private readonly SoilGrid _grid = new();
    internal void PreparePages() => _grid.Prepare();
    internal readonly World.CoastalForest Forest = new();
#if DEBUG
    public long PageLoads => _grid.PageLoads;
#endif
    private readonly Queue<Vector2I> _slopes = new();
    private readonly HashSet<Vector2I> _active = new();
    private readonly GroundCache<double> _bed;
    private readonly GroundCache<Vector2> _profiles;
    private ulong _owner;
    private int _lastRow = int.MinValue;
    private long _rowHash;
    public bool Grouped { get; set; }
    public bool Busy { get; set; }
    public int Pending => _slopes.Count;
    public int Samples => _bed.Count;
    public Godot.Collections.Array<Vector2I> Snapshot() => new(_slopes);

    public SandSimulation()
    {
        _bed = new(1024, 33, BedAt);
        _profiles = new(512, 23, LayerAt);
    }

    public void Reset(ulong owner)
    {
        _owner = owner;
        _grid.Reset(this);
        ClearPages();
        _slopes.Clear();
        _active.Clear();
        Grouped = Busy = false;
        _rubble = null;
        ClearBed();
    }

    private void ClearBed()
    {
        _bed.Clear();
        _profiles.Clear();
    }

    // Grading and material are immutable for the lifetime of a survey. Only storms move the
    // sand around the ship.
    public double Rock(Vector2I cell) => _bed.Get(cell) + Drifted(cell);

    public double Bond(Vector2I cell, double cut)
    {
        if (cut >= -.019) return 0;
        var layer = _profiles.Get(cell);
        double firm = Smooth(.5 * layer.X, 1.53 * layer.X, -cut);
        if (firm == 0) return 0;
        double cover = Smooth(.012, .079, cut + _grid.FloorDepth(cell));
        double wet = layer.Y * (.06 + .94 * Smooth(.72 * layer.X, layer.X + .30, -cut));
        return firm * (1 - cover) * (.23 + .77 * wet);
    }

    private static int Mod3(long x) => (int)((x % 3 + 3) % 3);

    public void Wake(Vector2I cell)
    {
        // Coalesce visits, never heights. Every visit still resolves all
        // eight edges at the full grid pitch, including on negative tiles.
        if (Busy)
        {
            cell.Y += 1 - Mod3(cell.Y + 1);
            if (_lastRow != cell.Y)
            {
                _lastRow = cell.Y;
                _rowHash = GD.Hash((long)cell.Y);
            }
            cell.X += 1 - Mod3(cell.X + 1 + _rowHash);
        }
        else if (Grouped) cell = new Vector2I(cell.X & ~1, cell.Y & ~1);
        if (_active.Add(cell))
        {
            _slopes.Enqueue(cell);
            Stream?.Repair?.Queue(cell, 1);
        }
    }

    // Limit the donor before dividing material among recipients. A
    // post-write clamp would manufacture grains, especially on a slope.
    private double Supply(Vector2I cell, double offset, double request)
    {
        if (offset - request >= -TerrainField.ThinCover) return request;
        return Min(request, SupportDepth(cell.X * Pitch, cell.Y * Pitch, offset));
    }

    // Deep open dunes have no finite geological floor. Bound network
    // relief there too, including older private camp snapshots.
    internal bool ValidSurface(Vector2I cell, ref float value)
    {
        if (!(value is >= -16 and <= 4)) return false;
        if (value >= -TerrainField.ThinCover) return true;
        double depth = SupportDepth(cell.X * Pitch, cell.Y * Pitch, 0);
        if (value < -depth - .016001) return false;
        if (value < -depth) value = (float)-depth;
        return true;
    }

    internal void InstallRows(Vector2I origin, ReadOnlySpan<float> heights, ReadOnlySpan<byte> pressure) =>
        _grid.Install(origin, heights, pressure);

    private void Transfer(Vector2I cell, double amount, double pressure = 0, bool enqueue = true, bool bank = false)
    {
        if (Abs(amount) < 1e-9 || Stream?.Repair is { Active: true } repair && !repair.Write(cell, pressure)) return;
        double height = _grid.Write(cell, amount, pressure);
        if (Stream?.Repair is { Active: true, Local: false, Preview: false } moving)
            moving.Changed(cell, height, _grid.Pressure(cell));
        if (enqueue && Abs(height) > (Grouped ? (bank ? .066 : .021) : .012)) Wake(cell);
    }

    private bool Move(Vector2I a, Vector2I b, double flux, bool weather = false)
    {
        if (Abs(flux) < 1e-9) return false;
        var repair = Stream?.Repair;
        if (repair is { Active: true })
        {
            if (!repair.CanMove(a, weather) || !repair.CanMove(b, weather)) return false;
            if (weather)
            {
                repair.Changed(a, _grid.Write(a, -flux, 0), _grid.Pressure(a));
                repair.Changed(b, _grid.Write(b, flux, 0), _grid.Pressure(b));
                return true;
            }
        }
        Transfer(a, -flux, enqueue: false);
        Transfer(b, flux, enqueue: false);
        return true;
    }

    public void Paint(Vector2I cell, double amount, double pressure, bool enqueue)
    {
        var repair = Stream?.Repair;
        if (repair != null) repair.Local = true;
        Transfer(cell, amount, pressure, enqueue);
        if (repair != null) repair.Local = false;
        _grid.Flush();
    }

    private static readonly Vector2I[] Neighbours =
    [
        Vector2I.Left, Vector2I.Right, Vector2I.Down, Vector2I.Up,
        new(-1, -1), new(1, 1), new(-1, 1), new(1, -1)
    ];

    // Clay holds a much steeper wall than sand, so a rut in mud stays open. But not
    // everywhere: where it is soft it slumps.
    private double Hold(Vector2I cell, double level) =>
        Mud(cell, level) is > 0 and var mud ? mud * Mix(-.42, 1.68, Smooth(.3, .6, Clay(cell).X)) : 0;

    // Dozens of columns that lie side by side ask in every tick. What rain makes of the ground is as
    // good as the same all over sixty centimetres and for a second, so they share one answer.
    private readonly (Vector3I Key, double Mud)[] _churned = new (Vector3I, double)[64];
    private double Mud(Vector2I cell, double level)
    {
        double x = cell.X * Pitch, z = cell.Y * Pitch;
        if (Soggy(x, z)) return Water(x, z, level).Mud;
        if (!Weather.Fallen(x, z)) return 0;
        var key = new Vector3I(cell.X >> 4, cell.Y >> 4, (int)SeaClock);
        ref var shared = ref _churned[(key.X & 7) + 8 * (key.Y & 7)];
        if (shared.Key != key) shared = (key, Terrain.Water.Churned((key.X + .5) * 16 * Pitch, (key.Y + .5) * 16 * Pitch, key.Z, Weather));
        return shared.Mud;
    }

    // Fixed work counts make backlog management independent of the GPU
    // and wall clock. Reawakened edges wait until the next physics tick.
    public void Relax(double dt, int budget, bool airborne, bool sliding, bool undercut, long fresh)
    {
        int pending = Pending;
        Grouped = pending > (Grouped ? 480 : 1280);
        Busy = pending > (Busy ? 3000 : 10600);
        if (pending == 0) return;
        budget += Min(61, pending / 14) + Min(58, Max(0, pending - 18500) / 180);
        double wake = .0016 + .0074 * Smooth(1000, 6500, pending);
        double transfer = dt * (1.1 + 3.6 * Smooth(1600, 7500, pending));
        if (!airborne)
        {
            budget += 86 + Min(112, pending / 12);
            if (fresh == 0 && !sliding) budget += Min(96, pending / 4);
            double settling = Smooth(128, 1250, pending);
            transfer = Max(transfer, dt * (1.1 + 2.9 * settling));
            wake = Max(wake, .0025 + .003 * settling);
        }
        else
        {
            if (pending > budget && undercut) budget += 64;
            if (Grouped) budget -= (int)Min(budget * 2 / 3, Max(0, fresh - 1200) / 33);
        }
        int limit = pending <= 3000 ? int.MaxValue : (airborne ? 280 : 440) + Min(210, pending / 90);
        int work = 0;
        for (int i = 0; i < Min(pending, budget) && work < limit; i++)
        {
            var cell = _slopes.Dequeue();
            _active.Remove(cell);
            var repair = Stream?.Repair;
            repair?.Queue(cell, -1);
            if (repair is { Active: true } && !repair.Moving(cell)) continue;
            double offset = _grid.Height(cell), bottom = double.PositiveInfinity, level = 0, hold = double.NaN;
            bool moved = false;
            foreach (var dir in Neighbours)
            {
                var other = cell + dir;
                double next = _grid.Height(other);
                if (Abs(next - offset) < .012 + wake) continue;
                if (double.IsPositiveInfinity(bottom))
                {
                    bottom = Rock(cell);
                    level = bottom + offset;
                }
                double bed = Rock(other), diff = level - (bed + next);
                double repose = .655 * SoilGrid.Pitch * (dir.X * dir.Y != 0 ? 1.41421356 : 1);
                double excess = Abs(diff) - Max(repose, Abs(bottom - bed) + .012);
                if (excess < wake) continue;
                if (Max(offset, next) < -.22) work++;
                var donor = diff > 0 ? cell : other;
                double donorDepth = diff > 0 ? offset : next;
                if (double.IsNaN(hold)) hold = Hold(cell, level);
                excess -= repose * hold;
                if (excess < wake) continue;
                double compact = _grid.Pressure(donor);
                if (excess < wake + .0042 * compact) continue;
                double bond = Bond(donor, donorDepth);
                excess -= .0042 * compact + .010 * bond;
                if (excess < wake) continue;
                double mobile = Smooth(.004, .055, donorDepth) * (1 - compact) * (1 - bond);
                double strength = (1 - .32 * compact) * (1 - .49 * bond) * (1 + .09 * mobile);
                double flux = Sign(diff) * Supply(donor, donorDepth, Min(transfer, excess * .405 + .00055) * strength);
                if (!Move(cell, other, flux)) continue;
                work++;
                if (!moved) Wake(cell);
                moved = true;
                Wake(other);
                level -= flux;
                offset -= flux;
            }
        }
        _grid.Flush();
    }
}
