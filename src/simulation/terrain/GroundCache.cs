using Godot;
using System.Numerics;

namespace Slipcrest.Simulation.Terrain;

/// <summary>Read-through cache for immutable ground samples. Cache tags
/// cover an 8×8 square of the soil lattice. Presence bits address individual
/// cells. A collision discards only clean values, never a rut or a pressure.</summary>
internal sealed class GroundCache<T>(int bins, int stride, Func<Vector2I, T> sample) where T : unmanaged
{
    private struct Header
    {
        internal Vector2I Sector;
        internal ulong Valid;
    }

    private Header[] _heads = [];
    private T[] _samples = [];
    public int Count { get; private set; }

    internal void Clear()
    {
        Count = 0;
        Array.Clear(_heads);
    }

    internal T Get(Vector2I cell)
    {
        if (_samples.Length == 0)
        {
            _heads = new Header[bins];
            _samples = GC.AllocateUninitializedArray<T>(64 * bins);
        }
        var sector = new Vector2I(cell.X >> 3, cell.Y >> 3);
        // A sheared wrap keeps adjacent sectors contiguous and gives a
        // tire a collision-free neighborhood about the size of a truck.
        int bin = unchecked(sector.X + stride * sector.Y) & (bins - 1);
        ref Header entry = ref _heads[bin];
        if (entry.Sector != sector)
        {
            Count -= BitOperations.PopCount(entry.Valid);
            entry.Valid = 0;
            entry.Sector = sector;
        }
        int index = (cell.X & 7) | ((cell.Y & 7) << 3);
        ulong bit = 1UL << index;
        ref T value = ref _samples[(bin << 6) | index];
        if ((entry.Valid & bit) == 0)
        {
            value = sample(cell);
            entry.Valid |= bit;
            ++Count;
        }
        return value;
    }
}
