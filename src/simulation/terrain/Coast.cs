using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>The ocean is the north edge of the world. Beyond the last
/// surveyed bar the shelf is 24 m deep and the water extends to the horizon.
/// A signed sediment channel distinguishes mud from stone and open sand.</summary>
internal static class Coast
{
    internal const int Start = -1536, Shelf = -3072, Blend = -1960;
    internal const int Rows = 768, Strip = 2048, Pages = 4;
    private const int Useful = Strip - 2, Period = Useful * Pages;
    internal const int Size = Rows * Pages * Strip;
    private static readonly Lazy<byte[]> Heights = new(() => Load("coast", 2 * Size));
    private static readonly Lazy<byte[]> Surface = new(() => Load("coast_light", 4 * Size));
    private static readonly Lazy<byte[]> Tide = new(() => Load("breakers", Size));
    private static readonly Lazy<byte[]> Mounds = new(() => Load("loam", 512 * 512 * 4));
    internal static byte[] Loam => Mounds.Value;
    internal static byte[] Reef => Tide.Value;
    internal static byte[] Bed => Heights.Value;
    internal static byte[] Layers => Surface.Value;
    private static byte[] Load(string name, int bytes)
    {
        var result = Godot.FileAccess.GetFileAsBytes($"res://assets/sand/{name}.bin");
        return result.Length == bytes ? result : throw new InvalidDataException(name);
    }

    private static int Address(double x, double z, out double u, out double v)
    {
        double col = x * .5 + Period * .5;
        col -= Floor(col / Period) * Period;
        int page = (int)col / Useful;
        double row = Clamp((z - Shelf) * .5, 0, Rows - 1.000001);
        u = col - (int)col;
        v = row - (int)row;
        return 1 + (int)col - page * Useful + ((int)row + page * Rows) * Strip;
    }

    internal static double Height(double x, double z)
    {
        if (z <= Shelf) return -24;
        int i = Address(x, z, out double u, out double v);
        var raw = Bed;
        double Value(int n) => raw[2 * n] | raw[2 * n + 1] << 8;
        double Row(int n) => Mix(Value(n), Value(n + 1), u);
        return Mix(Row(i), Row(i + Strip), v) / 256 - 96;
    }

    // X is the bed type, negative on stone and positive over peat. Y is
    // signed metres inland from the local waterline, clipped to -128…384.
    internal static Vector2 Sample(double x, double z)
    {
        if (z >= Start) return new(0, 384);
        if (z <= Shelf) return new(0, -128);
        int i = Address(x, z, out double u, out double v) * 4 + 2;
        var raw = Layers;
        double Row(int n) => Mix(raw[n], raw[n + 4], u);
        double Channel(int n) => Mix(Row(n), Row(n + Strip * 4), v);
        return new((float)((Channel(i) - 128) / 127), (float)(Channel(i + 1) * (512.0 / 255) - 128));
    }

    private static double Mound(double u, double v)
    {
        int i = (int)Floor(u), j = (int)Floor(v);
        int l = (i & 511) * 4, r = ((i + 1) & 511) * 4, t = (j & 511) * 2048, b = ((j + 1) & 511) * 2048;
        var raw = Loam;
        return Mix(Mix(raw[t + l], raw[t + r], u - i), Mix(raw[b + l], raw[b + r], u - i), v - j) - 128;
    }

    /// <summary>Hummocks, drains and roots under the trees, with a worn step
    /// where the turf ends above the water table. X is height over the survey,
    /// Y the height before that step. Trees and plants stand on this ground, so
    /// the wind phase does not move it. Matches loam_sample.</summary>
    internal static Vector2 Soil(double x, double z)
    {
        if (z >= Blend || z <= Shelf) return default;
        double cover = Smooth(.10, .62, Sample(x, z).X);
        if (cover == 0) return default;
        double h = .00125 * (.62 * Mound(32 * (.92 * x - .38 * z), 32 * (.38 * x + .92 * z)) +
            .80 * Mound(32 * (.36 * x + .31 * z) + 190, 32 * (.36 * z - .31 * x) + 310));
        double level = Height(x, z), t = level + 1.1 * h - .38;
        double worn = t > 0 ? 1 - Smooth(.25, 1.1, t) : 1 - Smooth(.10, .50, -t);
        return new((float)(cover * (h + .065 * worn * (2 * Smooth(-.022, .022, t) - 1))),
            (float)(cover * h));
    }

    // Depth of still water in a hollow of the low ground, or in a rut cut
    // through to the same water table. Matches standing in surface.gdshaderinc.
    private static double Standing(double x, double z, double cut)
    {
        double soil = Soil(x, z).Y, level = Height(x, z);
        if (soil == 0) return 0;
        double table = Mix(.075, .022, 1 - Smooth(-.030, -.012, soil));
        double depth = -soil - cut - Mix(table, .32, Smooth(.50, 1.75, level)) - .1 * (1 - Smooth(-.02, .05, level));
        if (depth <= 0) return 0;
        double dx = Height(x + 2, z) - Height(x - 2, z), dz = Height(x, z + 2) - Height(x, z - 2);
        return Max(0, depth - .2 * Smooth(.06, .15, Sqrt(dx * dx + dz * dz) / 4));
    }

    internal static double Ground(double x, double z) => Height(x, z) + Soil(x, z).X;

    // The wave-cut strip has half as many rows as the coast. Each sample
    // stores metres to rock (0..95) and the transmitted amplitude (0..1).
    internal static Vector2 Exposure(double x, double z)
    {
        if (z <= Shelf || z >= Shelf + Rows - 2) return new(95, 1);
        int address = Address(x, z, out double u, out double v);
        int page = address / (Strip * Rows);
        int i = 2 * (address - page * Strip * (Rows / 2));
        var raw = Reef;
        double Row(int n) => Mix(raw[n], raw[n + 2], u);
        double Value(int n) => Mix(Row(n), Row(n + 2 * Strip), v) / 255;
        return new((float)(95 * Value(i)), (float)Value(i + 1));
    }

    // The upper shore drains quickly, whereas the fine substrate in a
    // sheltered hollow wicks water further above the local water table.
    internal static Wash Water(double x, double z, double bed, double cut, double seconds)
    {
        if (bed >= 1.85) return default;
        var zone = Sample(x, z);
        double rock = Smooth(.06, .76, -zone.X);
        double peat = Smooth(.09, .84, zone.X);
        double mud = peat * (1 - Smooth(.12, 1.85, bed));
        double wet = 1 - Smooth(.18, 1.14, bed);
        double beach = (1 - rock - peat) * wet * (1 - Smooth(25, 135, zone.Y));
        double level = bed < 1.3 ? Surf.Elevation(x, z, Height(x, z), zone.Y, seconds) : 0;
        double depth = Max(level - bed, peat > .01 ? Standing(x, z, cut) : 0);
        return new(mud, Max(0, depth)) { Surface = Max(level, bed + depth), Beach = beach, Slick = rock * wet };
    }

    internal static double Cover(double x, double z)
    {
        if (z >= Blend) return 1;
        var zone = Sample(x, z);
        return (1 - .98 * Smooth(.03, .82, Abs(zone.X))) * Smooth(-12, 46, zone.Y);
    }
}
