using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>A place on the coast in metres: how far inland of the mean waterline it
/// lies, negative at sea, the share of the ocean swell that comes in there, the height
/// of the shallowest bed a wave has passed on its way, the same twenty-four metres
/// farther out, and how steeply the bed comes up.</summary>
internal readonly record struct Shore(double Inland, double Share, double Sill, double Pass, double Shelf);

/// <summary>The survey of Slipcrest Island, written by tools/island/bake.py.
/// Metres, X east, Z south, mean sea level at zero. One copy serves every world.
/// shaders/island.gdshaderinc reads the same bytes with the same filters: a
/// quadratic spline over the two-metre heights, and straight lines between the
/// four-metre layers.</summary>
internal static partial class Island
{
    internal const int Half = 4096, Fine = 4096, Coarse = 2048, Broad = 512;
    /// <summary>The seabed beyond the survey.</summary>
    internal const double Abyss = -60;
    /// <summary>The spline reads one sample to either side, so it ends before the last.</summary>
    private const double Edge = Half - 3;

    private static readonly byte[] Relief = Read("height", Fine * Fine * 2);
    private static readonly byte[] Tints = Read("tint", Coarse * Coarse * 4);
    private static readonly byte[] States = Read("state", Coarse * Coarse * 4);
    private static readonly byte[] Shares = Bare(Read("cover", Coarse * Coarse * 8));
    private static readonly byte[] Flows = new byte[Coarse * Coarse * 2];
    private static readonly ushort[] Levels = Pools(Read("water", Coarse * Coarse * 4));
    private static readonly ushort[] Shores = Words(Read("shore", Coarse * Coarse * 8)), Swells = Words(Read("swell", Broad * Broad * 2));

    internal static byte[] Read(string name, int length)
    {
        var data = Godot.FileAccess.GetFileAsBytes($"res://assets/island/{name}.bin");
        if (data.Length != length)
            throw new InvalidDataException($"Missing or invalid {name} survey. Run python3 tools/island/bake.py");
        return data;
    }

    internal static double Height(double x, double z)
    {
        if (!(Abs(x) < Edge && Abs(z) < Edge)) return Abyss;
        double height = Spline(Relief, Fine, (x + Half) * .5 + .5, (z + Half) * .5 + .5) / 128 - 64;
        double u = 2 * (x - Left) + .5, v = 2 * (z - Top) + .5;
        return u >= 1 && v >= 1 && u < Columns - 1 && v < Rows - 1 ? height + Spline(Lack, Columns, u, v) / 4096 - 8 : height;
    }

    private static double Spline(byte[] data, int wide, double u, double v)
    {
        int i = (int)u, j = (int)v;
        double f = u - i, g = v - j;
        // The weights of the spline on the three nearest samples.
        double a = .5 * (1 - f) * (1 - f), c = .5 * f * f, b = 1 - a - c;
        int n = 2 * (i - 1 + (j - 1) * wide);
        double Word(int k) => data[k] | data[k + 1] << 8;
        double Row(int k) => a * Word(k) + b * Word(k + 2) + c * Word(k + 4);
        double p = .5 * (1 - g) * (1 - g), r = .5 * g * g;
        return p * Row(n) + (1 - p - r) * Row(n + 2 * wide) + r * Row(n + 4 * wide);
    }

    /// <summary>How steep the bed is, over four metres.</summary>
    internal static double Slope(double x, double z)
    {
        double a = Height(x + 2, z) - Height(x - 2, z), b = Height(x, z + 2) - Height(x, z - 2);
        return Sqrt(a * a + b * b) / 4;
    }

    private static int Raw(int at) => Relief[at] | Relief[at + 1] << 8;

    /// <summary>A place between four samples of the four-metre layers.</summary>
    private readonly ref struct Spot
    {
        private readonly int _at;
        private readonly double _u, _v;

        internal Spot(double x, double z)
        {
            double u = Clamp((x + Half) * .25, 0, Coarse - 1.000001), v = Clamp((z + Half) * .25, 0, Coarse - 1.000001);
            _at = (int)u + (int)v * Coarse;
            (_u, _v) = (u - (int)u, v - (int)v);
        }

        internal double Of(byte[] data, int wide, int channel)
        {
            int n = _at * wide + channel, below = n + Coarse * wide;
            return Mix(Mix(data[n], data[n + wide], _u), Mix(data[below], data[below + wide], _u), _v);
        }

        internal double Of(ushort[] data, int wide, int channel)
        {
            int n = _at * wide + channel, below = n + Coarse * wide;
            return Mix(Mix(data[n], data[n + wide], _u), Mix(data[below], data[below + wide], _u), _v);
        }

        internal byte Near(byte[] data, int wide, int channel) =>
            data[(_at + (_u < .5 ? 0 : 1) + (_v < .5 ? 0 : Coarse)) * wide + channel];
    }

    /// <summary>The share of one material in the ground, from 0 to 1.</summary>
    internal static double Share(double x, double z, Soil soil) => new Spot(x, z).Of(Shares, 8, (int)soil) / 255;

    /// <summary>The properties of the ground, mixed from its materials.</summary>
    internal static Mixture Ground(double x, double z)
    {
        var spot = new Spot(x, z);
        Mixture result = default;
        for (int k = 0; k < 8; k++)
            if (spot.Of(Shares, 8, k) is > 0 and var share) result = result.Plus(Mixture.Of((Soil)k), share / 255);
        return result;
    }

    internal static Soil Dominant(double x, double z)
    {
        var spot = new Spot(x, z);
        int best = 0;
        for (int k = 1; k < 8; k++)
            if (spot.Near(Shares, 8, k) > spot.Near(Shares, 8, best)) best = k;
        return (Soil)best;
    }

    /// <summary>The ground from afar, in the colours of a screen.</summary>
    internal static Color Tint(double x, double z)
    {
        var spot = new Spot(x, z);
        return new((float)spot.Of(Tints, 4, 0) / 255, (float)spot.Of(Tints, 4, 1) / 255, (float)spot.Of(Tints, 4, 2) / 255);
    }

    /// <summary>How far traffic has worn the ground, from 0 to 1.</summary>
    internal static double Wear(double x, double z) => new Spot(x, z).Of(Tints, 4, 3) / 255;
    internal static double Moisture(double x, double z) => new Spot(x, z).Of(States, 4, 0) / 255;
    internal static double Growth(double x, double z) => new Spot(x, z).Of(States, 4, 2) / 255;

    /// <summary>Metres of loose material over whatever a wheel cannot dig.</summary>
    internal static double Loose(double x, double z) => new Spot(x, z).Of(States, 4, 1) / 64;

    internal static Shore Shore(double x, double z)
    {
        var spot = new Spot(x, z);
        return new(spot.Of(Shores, 4, 0) / 16 - 2048, Swell(x, z), spot.Of(Shores, 4, 1) / 1024 - 60, spot.Of(Shores, 4, 2) / 1024 - 60,
            spot.Of(Shores, 4, 3) / 262144);
    }

    /// <summary>Metres from the mean waterline, negative at sea.</summary>
    internal static double Inland(double x, double z) => new Spot(x, z).Of(Shores, 4, 0) / 16 - 2048;

    /// <summary>The way to the shore, or from it to the hills, as a unit vector.</summary>
    internal static Vector2 Ashore(double x, double z) =>
        new Vector2((float)(Inland(x + 6, z) - Inland(x - 6, z)), (float)(Inland(x, z + 6) - Inland(x, z - 6))).Normalized();

    /// <summary>The share of the ocean swell that arrives, from 0 to 1.</summary>
    internal static double Swell(double x, double z)
    {
        double u = Clamp((x + Half) / 16, 0, Broad - 1.000001), v = Clamp((z + Half) / 16, 0, Broad - 1.000001);
        int at = (int)u + (int)v * Broad;
        (u, v) = (u - (int)u, v - (int)v);
        return Mix(Mix(Swells[at], Swells[at + 1], u), Mix(Swells[at + Broad], Swells[at + Broad + 1], u), v) / 65535;
    }

    /// <summary>The level of a lake or stream at this point, even where the bed
    /// stands above it, and minus 64 far from any.</summary>
    internal static double Standing(double x, double z) => new Spot(x, z).Of(Levels, 1, 0) / 128 - 64;

    /// <summary>The same for one sample of the survey.</summary>
    internal static double Pool(int at) => Levels[at] / 128.0 - 64;

    internal static Vector2 Flow(double x, double z)
    {
        var spot = new Spot(x, z);
        return new((float)((spot.Of(Flows, 2, 0) - 128) / 16), (float)((spot.Of(Flows, 2, 1) - 128) / 16));
    }

    /// <summary>Whether water or mud can lie here at all.</summary>
    internal static bool Soggy(double x, double z) => new Spot(x, z).Near(States, 4, 3) != 0;

    // A lake is drawn and felt down to its very edge, so its level has to reach
    // a little way under the bank, but not out into the air where the land falls away.
    // The spare state byte marks wet ground.
    private static ushort[] Pools(byte[] water)
    {
        var level = new ushort[Coarse * Coarse];
        for (int i = 0; i < level.Length; i++)
        {
            level[i] = (ushort)(water[4 * i] | water[4 * i + 1] << 8);
            Flows[2 * i] = (byte)(water[4 * i + 2] ^ 128);
            Flows[2 * i + 1] = (byte)(water[4 * i + 3] ^ 128);
        }
        // As in Bare, workers may not wait for this initializer.
        byte[] relief = Relief;
        for (int pass = 0; pass < 3; pass++)
        {
            var from = (ushort[])level.Clone();
            Parallel.For(1, Coarse - 1, row =>
            {
                for (int i = row * Coarse + 1; i < (row + 1) * Coarse - 1; i++)
                {
                    if (from[i] != 0) continue;
                    int sum = 0, count = 0;
                    foreach (int at in stackalloc[] { i - 1, i + 1, i - Coarse, i + Coarse })
                    {
                        if (from[at] == 0) continue;
                        sum += from[at];
                        count++;
                    }
                    if (count == 0) continue;
                    int ground = 4 * (i % Coarse + i / Coarse * Fine);
                    if (pass == 0 || (relief[ground] | relief[ground + 1] << 8) >= sum / count) level[i] = (ushort)(sum / count);
                }
            });
        }
        // Anything the highest tide and its waves can reach is wet as well.
        for (int i = 0; i < level.Length; i++)
        {
            int raw = Raw(2 * (i % Coarse * 2 + i / Coarse * 2 * Fine));
            States[4 * i + 3] = (byte)(level[i] != 0 || States[4 * i] > 64 || raw < (64 + 3) * 128 ? 1 : 0);
        }
        return level;
    }

    private static ushort[] Words(byte[] data)
    {
        var words = new ushort[data.Length / 2];
        Buffer.BlockCopy(data, 0, words, 0, data.Length);
        return words;
    }
}
