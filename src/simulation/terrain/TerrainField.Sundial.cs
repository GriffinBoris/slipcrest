using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

public partial class TerrainField
{
    // Two metres per sample. The raw bed stores a signed change to the erg,
    // so the inner field and the entire perimeter remain bit-identical.
    private const int Side = 2048;
    private static readonly Lazy<byte[]> Canyon = new(() => Read("sundial", Side * Side * 2));
    private static readonly Lazy<byte[]> CanyonLayers = new(() => Read("sundial_light", Side * Side * 4));

    private const int GradeSide = Side / 2;
    private static readonly Lazy<byte[]> Subgrade = new(() => Read("subgrade", GradeSide * GradeSide));

    // Canyon and coast share two samplers. Both are 2048 samples wide, so
    // the four coastal strips simply follow the rows of the canyon.
    private static Image Atlas(Image.Format format, byte[] canyon, byte[] shore) =>
        Image.CreateFromData(Side, Side + Coast.Rows * Coast.Pages, false, format, [.. canyon, .. shore]);

    public Image RegionHeightImage() => Atlas(Image.Format.R16, Canyon.Value, Coast.Bed);
    public Image RegionLayersImage() => Atlas(Image.Format.Rgba8, CanyonLayers.Value, Coast.Layers);

    // The grade of the finished bed every two metres, from the open sea to the
    // southern rim. Distant ground is lit from its mips, so a crest stays sharp
    // long after the mesh has grown too coarse to hold it.
    private const int GradeRows = 2816;

    public Image GradeImage()
    {
        const int reach = 3, margin = reach + 3, width = Side + 2 * margin, rows = GradeRows + 2 * margin;
        var height = new float[rows * width];
        Parallel.For(0, rows, row =>
        {
            for (int i = 0, at = row * width; i < width; i++)
                height[at + i] = (float)Base(2 * (i - margin) - 2048, 2 * (row - margin) - 3072);
        });
        // Straight lines between four-metre samples turn a slanting bank into a
        // flight of steps. Round them off along both axes before measuring slopes.
        var round = new float[height.Length];
        foreach (int step in stackalloc[] { 1, width })
        {
            Parallel.For(0, rows, row =>
            {
                for (int at = row * width, end = at + width; at < end; at++)
                    round[at] = at < 2 * step || at >= height.Length - 2 * step ? height[at]
                        : .375f * height[at] + .25f * (height[at - step] + height[at + step])
                            + .0625f * (height[at - 2 * step] + height[at + 2 * step]);
            });
            (height, round) = (round, height);
        }

        // The survey rounds a brink over two of its cells. Push each grade away
        // from its surroundings, but never past the steepest or the flattest of
        // them, so the break returns and level sand stays level.
        float Brink(int at, int step)
        {
            float Grade(int n) => height[n - step] - height[n + step];
            float here = Grade(at), low = here, high = here, sum = 0;
            foreach (int next in stackalloc[] { -reach, reach, -reach * width, reach * width })
            {
                float side = Grade(at + next);
                low = MathF.Min(low, side);
                high = MathF.Max(high, side);
                sum += side;
            }
            return Math.Clamp(here + 3 * (here - .25f * sum), low, high) / 4;
        }
        var grade = new byte[GradeRows * Side * 2];
        Parallel.For(0, GradeRows, row =>
        {
            // Noise hides the steps of eight bits on long, low slopes.
            uint noise = (uint)row * 2654435769u | 1;
            for (int i = 0, at = row * Side * 2; i < Side; i++, at += 2)
            {
                int here = (row + margin) * width + i + margin;
                float x = Brink(here, 1), z = Brink(here, width);
                float scale = 127.5f / MathF.Sqrt(1 + x * x + z * z);
                noise ^= noise << 13;
                noise ^= noise >> 17;
                noise ^= noise << 5;
                grade[at] = (byte)(127.5f + x * scale + (noise & 0xffff) / 65536f);
                grade[at + 1] = (byte)(127.5f + z * scale + (noise >> 16) / 65536f);
            }
        });
        var image = Image.CreateFromData(Side, GradeRows, false, Image.Format.Rg8, grade);
        image.GenerateMipmaps();
        return image;
    }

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
        return new((float?)Slab.At(x, z)?.Rock(x, z) ?? Sample(n), Sample(n + 1));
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
