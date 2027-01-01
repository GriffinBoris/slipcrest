using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>The undisturbed ground of the island: its survey, the relief finer
/// than the survey, and how its materials lie. Wheels, sand, cameras and plants
/// read it here. shaders/island.gdshaderinc draws the same surface.</summary>
public partial class TerrainField : RefCounted
{
    /// <summary>The least that lies loose on solid rock.</summary>
    internal const double ThinCover = .018;
    private static readonly byte[] Hummocks = Asset("loam", 512 * 512 * 4);
    private static readonly byte[] Stones = Asset("contact", 256 * 256 * 3);

    private static byte[] Asset(string name, int length)
    {
        var data = Godot.FileAccess.GetFileAsBytes($"res://assets/sand/{name}.bin");
        return data.Length == length ? data : throw new InvalidDataException($"Invalid {name} relief");
    }

    internal static Image LoamImage() => Mipped(Image.CreateFromData(512, 512, false, Image.Format.Rgba8, Hummocks));
    internal static Image StonesImage() => Mipped(Image.CreateFromData(256, 256, false, Image.Format.Rgb8, Stones));

    private static Image Mipped(Image image)
    {
        image.GenerateMipmaps();
        return image;
    }

    /// <summary>How the sand lies around the ship, see Drifts. Without any it is the bare
    /// survey that landmarks stand on.</summary>
    internal Vector3 Lie;

    /// <summary>The surveyed bed and the sand that storms have laid on it.</summary>
    public double Base(double x, double z) => Island.Height(x, z) + Drifts.Height(x, z, Lie);

    // The one place where ground can lie below ground. A tunnel floor belongs to
    // whatever is under the hill at this height, so the answer needs no memory.
    // Wheels, bodies and cameras ask here.
    internal double Floor(double x, double z, double y = double.PositiveInfinity) => Under(x, z, y, out double floor) ? floor : Base(x, z);

    /// <summary>Whether something at this height is in a tunnel, a cutting or on a
    /// deck, and the floor there. No sand lies on it that a wheel could move.</summary>
    internal bool Under(double x, double z, double y, out double floor)
    {
        if (World.Groundwork.Passage(x, z) is { } passage) return passage.Below(x, y, z, Base(x, z), out floor, out _);
        floor = 0;
        return false;
    }

    /// <summary>Long low swells of loose sand. X is their height in metres and Y
    /// how softly the grains lie, from 0 to 1. Matches swell() in the shader.</summary>
    internal static Vector2 Swell(double x, double z)
    {
        const double scale = Tau / 16384;
        double u = x * scale, v = z * scale;
        double fold = Sin(812 * u + 351 * v + 1.53 * Sin(222 * v - 173 * u));
        double pocket = Cos(533 * v - 229 * u + 1.21 * fold);
        double softness = Clamp(.58 + .23 * fold + .29 * pocket, .10, .99);
        double swell = Sin(1753 * v - 732 * u + 1.61 * fold + .76 * pocket);
        double curl = Cos(2743 * u + 2292 * v + 1.47 * swell);
        double chop = Sin(6113 * v - 1032 * u + 1.87 * curl + fold);
        return new((float)((.038 * swell + .017 * curl + .008 * chop) * (.33 + .79 * softness)), (float)softness);
    }

    // Broad ribbons of loose sand alternate with crust the wind has scoured.
    // From -1 on the crust to 1 in the deepest pockets.
    internal static double Drift(double x, double z)
    {
        const double scale = Tau / 16384;
        double u = x * scale, v = z * scale;
        double stripe = Sin(221 * v - 78 * u + 2.37 * Sin(89 * u + 42 * v));
        double lobe = Cos(112 * u + 61 * v + 1.8 * Sin(73 * v - 29 * u));
        return 2 * Smooth(-.84, .84, .71 * stripe + .42 * lobe + .16 * Sin(317 * u + 115 * v + 2.4 * stripe)) - 1;
    }

    private static double Hummock(double u, double v)
    {
        int i = (int)Math.Floor(u), j = (int)Math.Floor(v);
        int l = (i & 511) * 4, r = ((i + 1) & 511) * 4, t = (j & 511) * 2048, b = ((j + 1) & 511) * 2048;
        return Mix(Mix(Hummocks[t + l], Hummocks[t + r], u - i), Mix(Hummocks[b + l], Hummocks[b + r], u - i), v - j) - 128;
    }

    /// <summary>Hummocks, drains and roots under turf and trees. Matches hummocks().</summary>
    internal static double Soil(double x, double z) =>
        .00125 * (.62 * Hummock(32 * (.92 * x - .38 * z), 32 * (.38 * x + .92 * z)) +
            .80 * Hummock(32 * (.36 * x + .31 * z) + 190, 32 * (.36 * z - .31 * x) + 310));

    private static double Stone(double u, double v, int channel)
    {
        double x = u * 256 - .5, z = v * 256 - .5;
        int i = (int)Math.Floor(x), j = (int)Math.Floor(z);
        int l = (i & 255) * 3 + channel, r = ((i + 1) & 255) * 3 + channel;
        int a = (j & 255) * 768, b = ((j + 1) & 255) * 768;
        return (Mix(Mix(Stones[a + l], Stones[a + r], x - i), Mix(Stones[b + l], Stones[b + r], x - i), z - j) - 128) * .000375;
    }

    // The relief of the scanned stones, plates and blocks. The same warped
    // projection draws them, so a tire climbs the stone that is in the picture.
    // Matches rubble() in shaders/contact.gdshaderinc.
    private static double Rubble(double x, double z, in Mixture m)
    {
        if (m.Stones + m.Plates + m.Blocks <= .001) return 0;
        double sx = Sin(.179 * x + .121 * z), sz = Cos(.203 * z - .082 * x);
        double bx = Sin(.863 * x - .439 * z + 1.84 * sz), bz = Sin(.531 * x + 1.017 * z + 1.57 * sx);
        double pocket = Sin(3.452 * x + 1.897 * z + 2.15 * bx + sz);
        double crown = Cos(3.971 * z - 2.37 * x + 2.26 * bz + sx);
        double mix = Smooth(.12, .88, .5 + .27 * pocket + .21 * crown + .16 * bx + .12 * sz);
        double ax = x + .94 * sx + .144 * bx, az = z + .83 * sz + .127 * bz;
        double u = x + .65 * sz - .136 * bx, v = z + .73 * sx - .143 * bz;
        double lens = .53 * pocket + .31 * crown + .16 * bx;
        double Layer(int channel, double size, double mass)
        {
            double a = Stone(ax / size, az / size, channel), inv = .847 / size;
            double b = Stone((.517 * u - .856 * v) * inv + .39, (.856 * u + .517 * v) * inv + .14, channel);
            return Mix(a, b, Smooth(.075, .925, mix + (b - a) * 13 * mix * (1 - mix))) + lens * mass;
        }
        double h = 0;
        if (m.Stones > .001) h += m.Stones * Layer(0, 3, .027);
        if (m.Plates > .001) h += m.Plates * Layer(1, 1.5, .009);
        if (m.Blocks > .001) h += m.Blocks * Layer(2, 2, .042);
        return h;
    }

    /// <summary>Everything about the undisturbed ground at one point.</summary>
    internal readonly record struct Bed(double Lift, double Loose, Vector2 Layer, Mixture Soil);

    /// <summary>The section of a worn track: X is its height as a share of the ruts,
    /// with a bank outside them, and Y is one in a rut. Matches ruts().</summary>
    private static Vector2 Ruts(double x, double z)
    {
        double away = Island.Line(x, z) + .2 * Sin(.131 * x + .087 * z + 1.3 * Sin(.049 * z - .037 * x));
        double rut = Max(0, 1 - Square((away - .82) / .55)), bank = Max(0, 1 - Square((away - 1.75) / .6));
        rut *= rut;
        return new((float)(.45 * bank * bank - rut), (float)rut);
    }

    private static double Square(double a) => a * a;

    // Traffic wears the relief down and packs what is left.
    private static double Lift(double x, double z, in Mixture m, double wear, out double softness)
    {
        var swell = m.Swell > .001 || m.Drifts > .001 ? Swell(x, z) : new(0, .5f);
        double lift = m.Swell * swell.X + Rubble(x, z, m);
        if (m.Hummock > .001) lift += m.Hummock * Soil(x, z);
        if (m.Beds > .3) lift += Ledges(x, z, Smooth(.3, .8, m.Beds));
        softness = swell.Y;
        lift *= 1 - .7 * wear;
        return wear > .02 ? lift + .5 * m.Cap * wear * Ruts(x, z).X : lift;
    }

    /// <summary>The height of the finished ground over the survey.</summary>
    public double Lift(double x, double z) => Lift(x, z, Island.Ground(x, z), Island.Wear(x, z), out _);

    internal Bed Read(double x, double z)
    {
        var m = Island.Ground(x, z);
        double wear = Island.Wear(x, z), lift = Lift(x, z, m, wear, out double softness), loose = m.Loose;
        if (m.Drifts > .001)
        {
            double zone = Drift(x, z);
            double drift = Mix(softness, zone > 0 ? .995 : .08, .69 * Abs(zone));
            loose += m.Drifts * (Mix(drift, 1, Slip(x, z)) - .5);
        }
        if (wear > .02) wear *= .6 + .4 * Ruts(x, z).Y;
        loose = Mix(Clamp(loose, 0, 1), .12, .8 * wear);
        return new(lift, loose, Layering(x, z, loose, m.Cap, m.Damp), m);
    }

    /// <summary>How close the bed is to the slope at which sand runs, from 0 to 1.
    /// A slip face is nothing but sand that has just slid, so it lies loose all
    /// through and has no strength left to push against.</summary>
    internal static double Slip(double x, double z) => Smooth(.48, .61, Island.Slope(x, z));

    /// <summary>X is the depth at which the bed turns firm, Y how damp it is there.</summary>
    internal static Vector2 Layering(double x, double z, double loose, double cap, double damp)
    {
        const double scale = Tau / 16384;
        double u = x * scale, v = z * scale;
        double seam = Sin(243 * u + 119 * v + 1.47 * Sin(58 * v - 77 * u));
        double basin = Cos(51 * u - 108 * v + 1.61 * seam);
        return new((float)(cap + .16 * loose + .034 * seam), (float)(damp * (.16 + .78 * Smooth(-.68, .93, basin))));
    }

    /// <summary>Loose cover above rock, clay or a graded bed. The survey stops
    /// counting where a wheel could never reach the bottom.</summary>
    internal static double SedimentDepth(double x, double z)
    {
        double loose = Island.Loose(x, z);
        return loose > 3.8 ? double.PositiveInfinity : Max(ThinCover, loose);
    }
}
