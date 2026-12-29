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

    // Keep all three districts on the existing two samplers. Each long
    // coastal strip borrows one column from its neighbor on both sides.
    private static Image Atlas(Image.Format format, byte[] park, byte[] canyon, byte[] shore)
    {
        var atlas = Image.CreateEmpty(Side, Side * 2 + Coast.Rows * Coast.Pages, false, format);
        using var top = Image.CreateFromData(Side, Side, false, format, park);
        using var bottom = Image.CreateFromData(Side, Side, false, format, canyon);
        var rect = new Rect2I(0, 0, Side, Side);
        atlas.BlitRect(top, rect, default);
        atlas.BlitRect(bottom, rect, new Vector2I(0, Side));
        using var coast = Image.CreateFromData(Side, Coast.Rows * Coast.Pages, false, format, shore);
        atlas.BlitRect(coast, new Rect2I(0, 0, Side, Coast.Rows * Coast.Pages), new Vector2I(0, Side * 2));
        return atlas;
    }

    public Image ParkImage() => Atlas(Image.Format.R16, Park.Value, Canyon.Value, Coast.Bed);
    public Image LightImage() => Atlas(Image.Format.Rgba8, Read("park_light", Side * Side * 4), CanyonLayers.Value, Coast.Layers);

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

    // The evaporite crust occupies only the center of the old lake.
    // Match playa() in the terrain shader including the tilted shoreline.
    private static double LakeCrust(double x, double z)
    {
        if (Abs(x + 910) >= 240 || Abs(z + 545) >= 174) return 0;
        double u = (x + 910) * .69, v = z + 545 + u * .13;
        return 1 - Smooth(67, 145, Sqrt(u * u + v * v));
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
        double road = .69 * (1 - Smooth(2.8, 5.4, 12 * (1 - bed.Y)));
        double exposure = Max(Max(bed.X, road), .91 * LakeCrust(x, z));
        if (exposure <= 0) return double.PositiveInfinity;
        double loose = 1 - exposure;
        return ThinCover + loose * (.066 / exposure + .76 * loose);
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
