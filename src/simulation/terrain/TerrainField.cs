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
    private Vector4[] _folds = [];
    private Vector2 _phase;
    private Vector2[] _shelters = [];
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

    private readonly record struct Wave(Vector2 Frequency, float Phase, Vector4 Amplitude);

    public Vector2 Phase => _phase;

    public Vector4[] Generate(long seed, Vector2[] shelters)
    {
        _phase = Vector2.Zero;
        _shelters = shelters;
        if (seed == 0) return _folds = [];

        // Sample the original RNG stream on the simulation thread. Each worker
        // owns a disjoint row, summing the bands in the same order on every CPU.
        using var random = new RandomNumberGenerator { Seed = (ulong)seed };
        _phase = new Vector2(random.RandfRange(-123, 123), random.RandfRange(-123, 123));
        var waves = new List<Wave>(9);
        foreach (int band in new[] { 3, 5, 7, 10, 14, 22, 33, 52, 75 })
        {
            Vector2 Direction() => Vector2.FromAngle(random.RandfRange(-Mathf.Pi, Mathf.Pi));
            var k = (Direction() * band).Round() * (Mathf.Tau / Size);
            var bias = random.RandfRange(-Mathf.Pi, Mathf.Pi);
            var dir = Direction();
            var amplitude = new Vector4(dir.X, dir.Y, random.RandfRange(-.34f, .34f), 0) * (108f / band);
            waves.Add(new Wave(k, bias, amplitude));
        }
        var rows = new Vector4[Size * Size];
        Parallel.For(0, Size, new ParallelOptions { MaxDegreeOfParallelism = 4 }, j =>
        {
            foreach (var wave in waves)
            {
                double y = wave.Phase + (double)wave.Frequency.Y * j;
                for (int i = 0; i < Size; i++)
                    rows[j * Size + i] += wave.Amplitude * (float)Sin(y + (double)wave.Frequency.X * i);
            }
            for (int i = 0; i < Size; i++)
            {
                var coord = new Vector2(i < 128 ? i : i - Size, j < 128 ? j : j - Size) * 64;
                // Preserve the grade on surveyed traverses. Wind still
                // changes dunes beyond the foothills and sand at tyre scale.
                double weight = Smooth(1670, 2160, Max(Abs(coord.X), Abs(coord.Y - 512)));
                for (int a = 0; a < shelters.Length; a++)
                {
                    double near = a == 0 ? 332 : a == 4 ? 190 : 106;
                    weight = Min(weight, Smooth(near, near + 617, shelters[a].DistanceTo(coord)));
                }
                rows[j * Size + i] *= (float)weight;
            }
        });
        return _folds = rows;
    }

    public double Dunes(double x, double z)
    {
        double rise = 0;
        if (_folds.Length != 0)
        {
            double u = x / 64, v = z / 64;
            int l = (int)Floor(u) & 255, r = (l + 1) & 255;
            int t = ((int)Floor(v) & 255) * 256, b = (t + 256) & 65535;
            float f = (float)(u - Floor(u));
            Vector4 d = _folds[t + l].Lerp(_folds[t + r], f).Lerp(
                _folds[b + l].Lerp(_folds[b + r], f), (float)(v - Floor(v)));
            x += d.X;
            z += d.Y;
            rise = d.Z;
        }
        x /= 4;
        z /= 4;
        int i = (int)Floor(x) & 4095, j = (int)Floor(z) & 4095;
        int k = (i + 1) & 4095, a = j * 4096, bottom = ((j + 1) & 4095) * 4096;
        static double Sample(int at) => Height[at * 2] | Height[at * 2 + 1] << 8;
        double fx = x - Floor(x);
        return Mix(Mix(Sample(a + i), Sample(a + k), fx),
            Mix(Sample(bottom + i), Sample(bottom + k), fx), z - Floor(z)) / 128 - 128 + rise;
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
    private static double Edge(double x, double z) =>
        Smooth(755, 1022, Max(Max(x - 12288, Abs(z)), 755 + (12288 - x - 866) * (267.0 / 156)));
    public double Playa(double x, double z)
    {
        if (x > 11360) return 1 - Smooth(33, 109, Max(Abs(x - 11469), Abs(z) - 620));
        return LakeCrust(x, z);
    }

    public double Cover(double x, double z) =>
        z < Coast.Start ? Coast.Cover(x, z) :
        x > 11266 && x < 13310 && Abs(z) < 1022 ? Edge(x, z) * (1 - Playa(x, z)) : 1 - LakeCrust(x, z);

    public Color Flow(double x, double z)
    {
        double margin = Max(Abs(Wrap(x)), Abs(Wrap(z) - 174) - 420);
        if (margin <= 5) return default;
        double scale = Smooth(5, 17, margin);
        if (x > 11266 && x < 13310 && Abs(z) < 1022) scale *= Edge(x, z);
        double u = (x + 2.3 * _phase.X) / 64, v = (z - 1.7 * _phase.Y) / 64;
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
        else
        {
            for (int i = 1; i <= 5; i++)
                if (Abs(mx - _shelters[i].X) < 9)
                    strength *= Smooth(2.8, 8.5, Max(Abs(mx - _shelters[i].X), Abs(mz - _shelters[i].Y)));
        }
        if (strength == 0) return loam;
        double a = (x + _phase.X) / 16, b = (z + _phase.Y) / 16;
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
        double u = (x + _phase.X + 3.7 * flow.G) * Scale, v = (z + _phase.Y - 3.2 * flow.R) * Scale;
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
        double u = (x + _phase.X) * Scale, v = (z + _phase.Y) * Scale;
        double stripe = Sin(221 * v - 78 * u + 2.37 * Sin(89 * u + 42 * v));
        double lobe = Cos(112 * u + 61 * v + 1.8 * Sin(73 * v - 29 * u));
        double patch = .71 * stripe + .42 * lobe + .16 * Sin(317 * u + 115 * v + 2.4 * stripe);
        double result = (2 * Smooth(-.84, .84, patch) - 1) * Smooth(0, 116, edge);
        return Mix(result, -1, Playa(x, z));
    }

    public Vector2 Profile(double x, double z, double fresh)
    {
        double u = (x + _phase.X) * Scale, v = (z + _phase.Y) * Scale;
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
