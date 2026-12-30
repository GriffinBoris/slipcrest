using Godot;
using System.Runtime.InteropServices;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>
/// A bounded write-through working set. The simulation owns active and archived
/// images and publishes changed borders. A batch works directly on the native
/// RF/R8/RGH byte layouts, then publishes just its modified channels.
/// </summary>
internal sealed class SoilGrid
{
    internal const double Pitch = .0390625;
    internal const int Side = 128;
    // At most 36 MiB of image copies across all riders. One 300 m slide over
    // open sand touches over 200 tiles. Leave unmodified ground out of this
    // cache so long camera rays cannot evict tire contact.
    internal const int HotTiles = 256;
    private readonly Dictionary<Vector2I, Page?> _pages = new(HotTiles);
    private readonly Queue<Vector2I> _fifo = new(HotTiles);
    private readonly List<Page> _changed = new(HotTiles);
    private SandSimulation _world = null!;
    // Keep at most 24 used planes between rides. Every new cache entry
    // consumes one spare, even when existing edits require an image read.
    private const int Spares = 24;
    private readonly Stack<Planes> _free = new(Spares);

    private readonly record struct Planes(byte[] Height, byte[] Pressure, byte[] Floor);

    private static Planes Blank() =>
        new(new byte[Side * Side * 4], new byte[Side * Side], new byte[Side * Side * 4]);

    // Fill the existing spare slots behind the entry/travel cover. Do not
    // sample the world, change the eviction order or grow the cache.
    internal void Prepare()
    {
        int count = Math.Min(Spares, HotTiles - _pages.Count);
        while (_free.Count < count) _free.Push(Blank());
    }

    private Planes Load(SandSimulation.Patch patch, bool fresh)
    {
        bool reuse = _free.TryPop(out var planes);
        if (!fresh)
            return new(patch.Height.GetData(), patch.Pressure.GetData(), patch.Below.GetData());
        if (!reuse) return Blank();
        Array.Clear(planes.Height);
        Array.Clear(planes.Pressure);
        Array.Clear(planes.Floor);
        return planes;
    }

    private void Recycle(Page page)
    {
        if (_free.Count < Spares) _free.Push(page.Data);
    }

#if DEBUG
    internal long PageLoads { get; private set; }
#endif

    public void Reset(SandSimulation owner)
    {
        _world = owner;
        foreach (var page in _pages.Values)
            if (page != null) Recycle(page);
        _pages.Clear();
        _fifo.Clear();
        _changed.Clear();
    }

    internal static int Index(Vector2I cell) => ((cell.Y & 127) << 7) | (cell.X & 127);

    private sealed class Page(Vector2I key, Image height, Image density, Image substrate, bool readOnly, Planes data)
    {
        internal readonly Planes Data = data;
        private byte[] _height => Data.Height;
        private byte[] _pressure => Data.Pressure;
        private byte[] _floor => Data.Floor;
        internal readonly bool ReadOnly = readOnly;
        internal int Writes;
        internal bool Hot;
        private int _edges, _single;
        private bool _packedChanged, _floorChanged;

        internal float Height(int i) => MemoryMarshal.Cast<byte, float>(_height.AsSpan())[i];
        internal float Pressure(int i) => _pressure[i] / 255f;
        internal float FloorDepth(int i) => (float)MemoryMarshal.Cast<byte, Half>(_floor.AsSpan())[i * 2];

        // Godot truncates positive RF -> half samples instead of rounding
        // to nearest. Match the buried surface even after save and reload.
        private static Half Truncate(float value)
        {
            Half h = (Half)value;
            return (float)h > value ? Half.BitDecrement(h) : h;
        }

        internal double Edit(int i, double amount, double pressure)
        {
            ++Writes;
            _single = i;
            _edges |= (i & 127) == 0 ? (i == 0 ? 7 : 1) : (i < Side ? 2 : 0);
            ref float sample = ref MemoryMarshal.Cast<byte, float>(_height.AsSpan())[i];
            float before = sample;
            double value = before + amount;
            sample = (float)value;
            if (pressure == 0 && amount <= .00025 && value >= -.006) return value;

            double previous = Pressure(i), packed = previous;
            if (before < -.006 || value < -.006)
            {
                var floor = MemoryMarshal.Cast<byte, Half>(_floor.AsSpan());
                double depth = (float)floor[2 * i];
                if (amount > 0 && -before >= depth - .0005)
                {
                    floor[2 * i] = Truncate(-before);
                    floor[2 * i + 1] = Truncate((float)packed);
                    _floorChanged = true;
                }
                else if (amount < 0 && depth > 0 && value + depth <= .012 && before + depth > -.0005)
                {
                    packed = Max(packed, (float)floor[2 * i + 1] * (1 - Smooth(0, .012, value + depth)));
                }
            }
            if (pressure > 0) packed += (1 - packed) * Min(.81, pressure);
            else if (pressure < 0) packed *= Max(0, 1 + pressure);
            else if (amount > 0) packed *= Max(0, 1 - amount * 26);
            if (packed != previous)
            {
                _pressure[i] = (byte)((float)packed * 255f);
                _packedChanged = true;
            }
            return value;
        }

        internal void Install(int index, ReadOnlySpan<float> heights, ReadOnlySpan<byte> pressure)
        {
            var values = MemoryMarshal.Cast<byte, float>(_height.AsSpan());
            for (int i = 0; i < heights.Length; ++i)
            {
                int cell = index + (i & 15) + (i >> 4) * Side;
                values[cell] = heights[i];
                _pressure[cell] = pressure[i];
            }
            _edges = SandSimulation.AllEdges;
            _packedChanged = true;
            Writes += heights.Length;
        }

        internal void Publish(SandSimulation owner)
        {
            if (Writes == 0) return;
            if (Writes == 1)
            {
                // Sparse wind transport and individual edits should never
                // allocate or upload an entire tile for one changed sample.
                int x = _single & 127, y = _single >> 7;
                height.SetPixel(x, y, new Color(Height(_single), 0, 0));
                if (_packedChanged) density.SetPixel(x, y, new Color(Pressure(_single), 0, 0));
                if (_floorChanged) substrate.SetPixel(x, y, new Color(FloorDepth(_single),
                    (float)MemoryMarshal.Cast<byte, Half>(_floor.AsSpan())[_single * 2 + 1], 0));
            }
            else
            {
                Hot = true;
                height.SetData(Side, Side, false, Image.Format.Rf, _height);
                if (_packedChanged) density.SetData(Side, Side, false, Image.Format.R8, _pressure);
                if (_floorChanged) substrate.SetData(Side, Side, false, Image.Format.Rgh, _floor);
            }
            owner.Commit(key, _edges, Writes);
            Writes = _edges = 0;
            _floorChanged = _packedChanged = false;
        }
    }

    public void Invalidate(Vector2I key)
    {
        if (!_pages.TryGetValue(key, out var page)) return;
        _pages[key] = null; // Reserve its queue position until the next lookup.
        if (page == null) return;
        if (page.Writes > 0) page.Publish(_world);
        Recycle(page);
    }

    private Page? Lookup(Vector2I key, bool write)
    {
        bool known = _pages.TryGetValue(key, out var page);
        if (page != null && (!write || !page.ReadOnly)) return page;
        // Acquiring a cold tile can evict another tile. Invalidate is
        // synchronous so a compressed archive always sees the latest edits.
        bool fresh = false;
        var patch = write ? _world.Acquire(key, out fresh) : _world.Inspect(key);
        if (patch == null) return null;
        if (page != null) Recycle(page);
        if (!known)
        {
            if (_fifo.Count == HotTiles)
            {
                var victim = _fifo.Dequeue();
                // Give batches of tire edits a second chance. A camera or
                // wind scan through old patches should not evict all four
                // contact patches when the active footprint fills the cache.
                while (_pages[victim] is { Hot: true } recent)
                {
                    recent.Hot = false;
                    _fifo.Enqueue(victim);
                    victim = _fifo.Dequeue();
                }
                Invalidate(victim);
                _pages.Remove(victim);
            }
            _fifo.Enqueue(key);
        }
        page = new Page(key, patch.Height, patch.Pressure, patch.Below, patch.Temporary, Load(patch, fresh));
#if DEBUG
        PageLoads++;
#endif
        patch.ReleaseTemporary();
        _pages[key] = page;
        return page;
    }

    private Page? Read(Vector2I cell) => Lookup(new Vector2I(cell.X >> 7, cell.Y >> 7), false);
    internal double Height(Vector2I cell) => Read(cell)?.Height(Index(cell)) ?? 0;
    internal double Pressure(Vector2I cell) => Read(cell)?.Pressure(Index(cell)) ?? 0;
    internal double FloorDepth(Vector2I cell) => Read(cell)?.FloorDepth(Index(cell)) ?? 0;

    internal double Write(Vector2I cell, double amount, double pressure)
    {
        var page = Lookup(new Vector2I(cell.X >> 7, cell.Y >> 7), true)!;
        if (page.Writes == 0) _changed.Add(page);
        return page.Edit(Index(cell), amount, pressure);
    }

    internal void Install(Vector2I cell, ReadOnlySpan<float> heights, ReadOnlySpan<byte> pressure)
    {
        var page = Lookup(new(cell.X >> 7, cell.Y >> 7), true)!;
        page.Install(Index(cell), heights, pressure);
        page.Publish(_world);
    }

    internal void Flush()
    {
        if (_changed.Count == 0) return;
        foreach (var page in _changed) page.Publish(_world);
        _changed.Clear();
    }
}
