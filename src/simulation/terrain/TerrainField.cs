using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>Immutable survey inputs shared by rides. Wind coordinates match surface.gdshaderinc.</summary>
public partial class TerrainField : RefCounted
{
    // Set once before a ride begins. Shared survey bytes stay immutable.
    public bool Flooded { get; internal set; } = true;
    private const int Size = 256;
    private const double Scale = Tau / 16384;
    private static readonly byte[] Height = Read("erg", 4096 * 4096 * 2);
    private static readonly byte[] Relief = Read("relief", 1024 * 1024 * 4);
    private static readonly byte[] Wind = Read("windfield", Size * Size * 4);
    private static readonly byte[] Banks = Read("drifts", 512 * 512 * 4);
    private bool _surveyed;

    internal static byte[] Read(string name, int length)
    {
        var data = Godot.FileAccess.GetFileAsBytes($"res://assets/sand/{name}.bin");
        if (data.Length != length) throw new InvalidDataException($"Invalid {name} survey");
        return data;
    }

    // Render textures are built lazily from the same surveys used by tire contact.
    // Keep a single CPU copy even when the game creates several worlds.
    public int HeightBytes => Height.Length;
    public int ReliefBytes => Relief.Length;
    public Image HeightImage() => Image.CreateFromData(4096, 4096, false, Image.Format.R16, Height);
    public Image ReliefImage() => Image.CreateFromData(1024, 1024, false, Image.Format.Rgba8, Relief);
    public Image LoamImage() => Image.CreateFromData(512, 512, false, Image.Format.Rgba8, Coast.Loam);
    public Image FlowImage() => Image.CreateFromData(Size, Size, false, Image.Format.Rgba8, Wind);
    public Image DriftImage() => Image.CreateFromData(512, 512, false, Image.Format.Rgba8, Banks);

    public static double Dunes(double x, double z)
    {
        x /= 4;
        z /= 4;
        int i = (int)Floor(x) & 4095, j = (int)Floor(z) & 4095;
        int k = (i + 1) & 4095, a = j * 4096, bottom = ((j + 1) & 4095) * 4096;
        static double Sample(int at) => Height[at * 2] | Height[at * 2 + 1] << 8;
        double fx = x - Floor(x);
        return Mix(Mix(Sample(a + i), Sample(a + k), fx),
            Mix(Sample(bottom + i), Sample(bottom + k), fx), z - Floor(z)) / 128 - 128;
    }

    private static double Ridge(double u, double v)
    {
        int i = (int)Floor(u), j = (int)Floor(v);
        int l = (i & 1023) * 4, r = ((i + 1) & 1023) * 4;
        int t = (j & 1023) * 4096, b = ((j + 1) & 1023) * 4096;
        return Mix(Mix(Relief[t + l], Relief[t + r], u - i),
            Mix(Relief[b + l], Relief[b + r], u - i), v - j) - 128;
    }

    private static Color SampleMap(byte[] data, int size, double u, double v)
    {
        int i = (int)Floor(u), j = (int)Floor(v), mask = size - 1;
        int l = i & mask, r = (i + 1) & mask, t = (j & mask) * size, b = ((j + 1) & mask) * size;
        float f = (float)(u - i);
        Color Pixel(int n) => new(data[n * 4] / 255f, data[n * 4 + 1] / 255f,
            data[n * 4 + 2] / 255f, data[n * 4 + 3] / 255f);
        return Pixel(t + l).Lerp(Pixel(t + r), f).Lerp(Pixel(b + l).Lerp(Pixel(b + r), f), (float)(v - j));
    }

    private static double Wrap(double x) => x - 16384 * Floor((x + 8192) / 16384);

    // Salt over silt, where two lakes dried out: the wide pan of Mirage Flats
    // and the bed of Lost Lake. Match playa() in surface.gdshaderinc.
    public static double Playa(double x, double z)
    {
        if (x > 700)
        {
            double a = (x - 1330) / 330, b = (z + 560) / 760, r = a * a + b * b;
            return r > 1.3 ? 0 : 1 - Smooth(.83, 1.04, Sqrt(r) + .03 * Sin(.021 * z + 1.7 * Sin(.013 * x)));
        }
        if (Abs(x + 910) >= 240 || Abs(z + 545) >= 174) return 0;
        double u = (x + 910) * .69, v = z + 545 + u * .13;
        return 1 - Smooth(67, 145, Sqrt(u * u + v * v));
    }

    public double Cover(double x, double z) => z < Coast.Start ? Coast.Cover(x, z) : 1 - Playa(x, z);

    public Color Flow(double x, double z)
    {
        double margin = Max(Abs(Wrap(x)), Abs(Wrap(z) - 174) - 420);
        if (margin <= 5) return default;
        double scale = Smooth(5, 17, margin);
        double u = x / 64, v = z / 64;
        var gust = SampleMap(Wind, 256, 41 * u + 17 * v, 41 * v - 17 * u);
        var front = SampleMap(Wind, 256, 13 * u - 8 * v, 13 * v + 8 * u);
        return (gust * 1.42f + front * 1.04f - new Color(1.23f, 1.23f, 1.23f, 1.23f)) * (float)scale;
    }

    public double WindBed(double x, double z) => ReliefAt(x, z, Flow(x, z));

    private double ReliefAt(double x, double z, Color flow)
    {
        double loam = z < Coast.Blend ? Coast.Soil(x, z).X : 0;
        double strength = Cover(x, z);
        if (strength == 0 || z < Coast.Blend && strength < .0201) return loam;
        double mx = Wrap(x), mz = Wrap(z), margin = Max(Abs(mx), Abs(mz - 174) - 420);
        if (margin < 10)
        {
            strength *= .18 + .82 * Smooth(2.6, 6.7, margin);
            strength *= Smooth(2.8, 8.5, Max(Abs(mx), Abs(mz)));
        }
        if (strength == 0) return loam;
        double a = x / 16, b = z / 16;
        double dx = (2.2 * flow.R + .44 * flow.B) / 16, dz = (2.65 * flow.G - .38 * flow.A) / 16;
        double high = Ridge(479 * (a + dx) + 181 * (b + dz), 479 * (b + dz) - 181 * (a + dx));
        double low = Ridge(191 * (a - dz) + 147 * (b + dx) + 177, 219 * (b + dx) - 151 * (a - dz) + 359);
        double deposit = Clamp(1 + .69 * flow.B - .47 * flow.A, .21, 1.36);
        double bank = Clamp(.64 + .59 * flow.A - .18 * flow.B, .14, 1.18);
        double swell = 0;
        if (_surveyed)
        {
            double u = (a + 2.45 * dz + .32 * flow.B) * .5, v = (b - 2.45 * dx + .32 * flow.A) * .5;
            var shelf = SampleMap(Banks, 512, 211 * u - 117 * v + 37, 117 * u + 211 * v + 291);
            double pocket = Smooth(.075, .93, shelf.A + .23 * flow.B - .18 * flow.A);
            deposit *= .16 + .89 * pocket;
            bank *= .31 + .49 * pocket + .19 * Clamp(.5 + flow.R, 0, 1);
            swell = (shelf.R * 255.0 - 128) * (.87 + .19 * flow.B - .16 * flow.A);
        }
        return loam + strength * .00125 * (high * deposit + low * bank + swell);
    }

    public Vector2 Sheet(double x, double z)
    {
        var flow = Flow(x, z);
        double u = (x + 3.7 * flow.G) * Scale, v = (z - 3.2 * flow.R) * Scale;
        double fold = Sin(812 * u + 351 * v + 1.53 * Sin(222 * v - 173 * u));
        double pocket = Cos(533 * v - 229 * u + 1.21 * fold);
        double softness = Clamp(.58 + .23 * fold + .29 * pocket + .27 * flow.B - .16 * flow.A, .10, .99);
        double swell = Sin(1753 * v - 732 * u + 1.61 * fold + .76 * pocket + 3.1 * flow.B);
        double curl = Cos(2743 * u + 2292 * v + 1.47 * swell + 2.2 * flow.A);
        double chop = Sin(6113 * v - 1032 * u + 1.87 * curl + fold);
        double height = (.038 * swell + .017 * curl + .008 * chop) * (.33 + .79 * softness);
        if (_surveyed) height *= .45 + .47 * Smooth(-.42, .55, flow.B - .68 * flow.A);
        height *= 1 - .86 * Playa(x, z);
        return new Vector2((float)(height + ReliefAt(x, z, flow)), (float)softness);
    }

    public double Drift(double x, double z)
    {
        double edge = Max(Abs(Wrap(x)) - 48, Abs(Wrap(z - 174)) - 420);
        if (edge <= 0) return 0;
        double u = x * Scale, v = z * Scale;
        double stripe = Sin(221 * v - 78 * u + 2.37 * Sin(89 * u + 42 * v));
        double lobe = Cos(112 * u + 61 * v + 1.8 * Sin(73 * v - 29 * u));
        double patch = .71 * stripe + .42 * lobe + .16 * Sin(317 * u + 115 * v + 2.4 * stripe);
        double result = (2 * Smooth(-.84, .84, patch) - 1) * Smooth(0, 116, edge);
        return Mix(result, -1, Playa(x, z));
    }

    public Vector2 Profile(double x, double z, double fresh)
    {
        double u = x * Scale, v = z * Scale;
        double seam = Sin(243 * u + 119 * v + 1.47 * Sin(58 * v - 77 * u));
        double basin = Cos(51 * u - 108 * v + 1.61 * seam);
        double damp = (.16 + .78 * Smooth(-.68, .93, basin)) * (1 - Playa(x, z));
        double thickness = .054 + .16 * fresh + .034 * seam;
        if (z < Coast.Blend)
        {
            var zone = Coast.Sample(x, z);
            double peat = Smooth(.1, .83, zone.X);
            thickness = Mix(thickness, .12 + .038 * seam, peat);
            damp = Mix(damp, 1, Max(peat, 1 - Smooth(10, 46, zone.Y)));
        }
        return new Vector2((float)thickness, (float)damp);
    }
}
