using Godot;
using static System.Math;

namespace Slipcrest.Simulation.Terrain;

public partial class SandSimulation
{
    private readonly List<Patch> _shore = new();

    // Work through one page in small blocks. Sample the intervening
    // crests too, so a longer shoreline cannot alias the wave period.
    private void Swash()
    {
        int blocks = Min(8, 2 * _shore.Count);
        long first = (long)Round(Clock * 120) * blocks;
        double interval = Min(Clock, _shore.Count * 256.0 / (blocks * 120));
        int samples = Clamp((int)Ceiling(interval / .55), 1, 16);
        Span<double> waves = stackalloc double[samples];
        for (int n = 0; n < blocks; n++)
        {
            long index = first + n;
            var patch = _shore[(int)(index / 256 % _shore.Count)];
            int block = (int)(index * 73 & 255);
            var origin = patch.Key * Side + new Vector2I((block & 15) * 8, (block >> 4) * 8);
            double x = (origin.X + 3.5) * Pitch, z = (origin.Y + 3.5) * Pitch;
            double h = Island.Height(x, z);
            var shore = Island.Shore(x, z);
            double high = double.NegativeInfinity;
            for (int j = 0; j < samples; j++)
            {
                waves[j] = Sea.Elevation(x, z, h, shore.X, shore.Y, SeaClock - j * interval / samples);
                high = Max(high, waves[j]);
            }
            for (int i = 0; i < 64; ++i)
            {
                var cell = origin + new Vector2I(i & 7, i >> 3);
                double value = _grid.Height(cell);
                if (Abs(value) < .0001 || Rock(cell) + value >= high) continue;
                WashEdge(cell, value, high, waves, interval);
            }
        }
        _grid.Flush();
    }

    // The higher of the two edited surfaces must be submerged. Short
    // hops eat into the walls while longer ones carry sand over the lip.
    private void WashEdge(Vector2I a, double value, double high, ReadOnlySpan<double> waves, double interval)
    {
        int sign = Sign(value);
        var b = a;
        double gap = .0001, crest = Rock(a) + value;
        for (int j = 0; j < 8; j++)
        {
            var next = a + Neighbours[j & 3] * (j < 4 ? 1 : 4);
            if (!_resident.ContainsKey(new(next.X >> 7, next.Y >> 7))) continue;
            double other = _grid.Height(next);
            double delta = sign * (value - other);
            if (delta <= gap || Rock(next) + other >= high) continue;
            gap = delta;
            b = next;
        }
        if (b == a) return;
        crest = Max(crest, Rock(b) + _grid.Height(b));
        int wet = 0;
        foreach (double level in waves)
            if (level > crest) wet++;
        var donor = sign > 0 ? a : b;
        double amount = Min(gap * .4, Min(.00031, gap * .035) * interval * wet / waves.Length);
        double flux = sign * Supply(donor, _grid.Height(donor), amount);
        Transfer(a, -flux, enqueue: false);
        Transfer(b, flux, enqueue: false);
    }

    // Suspended clumps fan out while sinking. The discrete tent sums to
    // radius² per axis at any subcell position, including across a tile
    // boundary. Its integral is exactly the material carried by this packet.
    private void SettleSediment(Vector2 at, double amount, Vector2 spread, double age)
    {
        double diffusion = Sqrt(.012 * age) / Pitch;
        int radius = Clamp((int)Ceiling(Max(2 + diffusion + .35 * spread.Length(), Sqrt(amount / .025))), 2, 12);
        var center = (Vector2I)at.Floor();
        var fraction = at - (Vector2)center;
        double scale = amount / (radius * radius * radius * radius);
        for (int z = 1 - radius; z <= radius; ++z)
        {
            double row = scale * (radius - Abs(z - (double)fraction.Y));
            for (int x = 1 - radius; x <= radius; ++x)
            {
                double share = row * (radius - Abs(x - (double)fraction.X));
                Transfer(center + new Vector2I(x, z), share, bank: true);
            }
        }
        _grid.Flush();
    }
}
