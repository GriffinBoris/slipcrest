using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

public partial class TerrainField
{
    // Two metres per sample. The raw bed stores a signed change to the erg,
    // so the inner field and the entire perimeter remain bit-identical.
    private static readonly Lazy<byte[]> Canyon = new(() => Read("sundial", Side * Side * 2));
    private static readonly Lazy<byte[]> CanyonLayers = new(() => Read("sundial_light", Side * Side * 4));

    private const int GradeSide = Side / 2;
    private static readonly Lazy<byte[]> Subgrade = new(() => Read("subgrade", GradeSide * GradeSide));

    // Canyon and coast share two samplers. Both are 2048 samples wide, so
    // the four coastal strips simply follow the rows of the canyon.
    private static Image Atlas(Image.Format format, byte[] canyon, byte[] shore) =>
        Image.CreateFromData(Side, Side + Coast.Rows * Coast.Pages, false, format, [.. canyon, .. shore]);

    public Image ParkImage() => Atlas(Image.Format.R16, Canyon.Value, Coast.Bed);
    public Image LightImage() => Atlas(Image.Format.Rgba8, CanyonLayers.Value, Coast.Layers);

    private static bool InCanyon(double x, double z) => Abs(x) < 2044 && Abs(z - 512) < 2044;

    private static double ReliefChange(double x, double z)
    {
        if (!InCanyon(x, z) || (Abs(x) < 270 && z is > -280 and < 270)) return 0;
        return SurveyHeight(Canyon.Value, (x + 2048) * .5, (z + 1536) * .5) - 256;
    }

    // Blue is exposed sandstone. Alpha is an inverse distance field for
    // grading, tyre contact, clearances, grass and the gravel material.
    public static Vector2 Sundial(double x, double z)
    {
        if (!InCanyon(x, z)) return default;
        var data = CanyonLayers.Value;
        double u = (x + 2048) * .5, v = (z + 1536) * .5;
        int n = ((int)u + (int)v * Side) * 4 + 2;
        double f = u - (int)u;
        double Row(int k) => Mix(data[k], data[k + 4], f);
        float Sample(int k) => (float)(Mix(Row(k), Row(k + Side * 4), v - (int)v) / 255);
        return new(Sample(n), Sample(n + 1));
    }

    internal static double Trail(double x, double z) => 12 * (1 - Sundial(x, z).Y);

    // The compact gravel at the top affects grip. The underlying cut or
    // fill determines how far a spinning wheel can excavate. Four metres
    // between soundings, with a continuous bed across every junction.
    private static double RoadDepth(double x, double z)
    {
        var data = Subgrade.Value;
        double u = (x + 2048) * .25, v = (z + 1536) * .25;
        int n = (int)u + (int)v * GradeSide;
        double f = u - (int)u;
        double Row(int i) => Mix(data[i], data[i + 1], f);
        return .005 * Mix(Row(n), Row(n + GradeSide), v - (int)v);
    }

    internal const double ThinCover = .018;

    // Loose cover above hard sandstone, graded roadbed or evaporites.
    // Thin dust on a bare block gives way to deeper colluvium on the
    // shoulders. The depth tends to infinity in unbounded dune sand.
    internal static double SedimentDepth(double x, double z)
    {
        if (z < Coast.Start)
        {
            var type = Coast.Sample(x, z).X;
            if (type < -.01) return ThinCover + .14 * (1 + type) / -type;
            if (type > .1) return .19 + .31 * (1 - type) / type;
            return double.PositiveInfinity;
        }
        if (!InCanyon(x, z)) return double.PositiveInfinity;
        var bed = Sundial(x, z);
        double exposure = Max(bed.X, .91 * Playa(x, z));
        double loose = 1 - exposure;
        double rock = exposure > 0 ? ThinCover + loose * (.066 / exposure + .76 * loose) : double.PositiveInfinity;
        double road = 1 - Smooth(2.8, 5.4, 12 * (1 - bed.Y));
        if (road <= 0) return rock;
        // A trail crossing rock can't deepen it. Fade the fill constraint
        // into the open dune on both shoulders, with no vertical ledge.
        return Min(rock, Max(ThinCover, RoadDepth(x, z)) / road);
    }

    private static double SurveyHeight(byte[] data, double u, double v)
    {
        int i = (int)u + (int)v * Side;
        double f = u - (int)u;
        double Sample(int n) => data[2 * n] | data[2 * n + 1] << 8;
        double Row(int n) => Mix(Sample(n), Sample(n + 1), f);
        return Mix(Row(i), Row(i + Side), v - (int)v) / 128;
    }
}
