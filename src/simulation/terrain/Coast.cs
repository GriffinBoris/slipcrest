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
    internal static Wash Water(double x, double z, double bed, double seconds)
    {
        if (bed >= 1.85) return default;
        var zone = Sample(x, z);
        double rock = Smooth(.06, .76, -zone.X);
        double peat = Smooth(.09, .84, zone.X);
        double mud = peat * (1 - Smooth(.12, 1.85, bed));
        double wet = 1 - Smooth(.18, 1.14, bed);
        double beach = (1 - rock - peat) * wet * (1 - Smooth(25, 135, zone.Y));
        double level = bed < 1.3 ? Surf.Elevation(x, z, Height(x, z), zone.Y, seconds) : 0;
        return new(mud, Max(0, level - bed)) { Surface = level, Beach = beach, Slick = rock * wet };
    }

    internal static double Cover(double x, double z)
    {
        if (z >= Blend) return 1;
        var zone = Sample(x, z);
        return (1 - .98 * Smooth(.03, .82, Abs(zone.X))) * Smooth(-12, 46, zone.Y);
    }
}
