using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>The tide and the waves around the island, in closed form, so every
/// rider and replica sees the same crest. shaders/surf.gdshaderinc repeats it.</summary>
internal static class Sea
{
    /// <summary>One day of the sky. Every wave completes whole cycles in it.</summary>
    internal const double Period = 720, Range = .9;

    internal static double Tide(double seconds) => Range * Sin(seconds % Period * (Tau / Period));

    /// <summary>How high the sea stood lately. Sand dries slower than water leaves.</summary>
    internal static double Mark(double seconds) => Max(Tide(seconds), Tide(seconds - 45));

    /// <summary>The level of the sea over a bed at height h. Waves bend toward the
    /// shore because their phase follows the distance to it. Far out, where the
    /// survey stops counting, they run with the trade wind instead.</summary>
    internal static double Elevation(double x, double z, double h, double inland, double share, double seconds)
    {
        double t = seconds % Period * (Tau / Period), tide = Range * Sin(t);
        double depth = tide - h;
        double lee = tide + .009 * Sin(.61 * x + 1.18 * z - 328 * t) + .005 * Sin(-1.2 * x + 2.3 * z - 446 * t);
        double energy = share * (1 - Smooth(60, 330, inland));
        if (energy <= .002) return lee;
        double near = Smooth(-470, -300, inland);
        double a = 0, b = 0, level = 0;
        if (near > 0)
        {
            // Fronts close up over the shoals and never lie quite straight.
            double bend = Max(0, inland + 92), y = inland + .00251 * bend * bend;
            double bow = 1.3 * Sin(.0113 * x + .0071 * z) + .9 * Sin(.0191 * z - .0127 * x);
            level = near * Waves(.034 * x - .021 * z, .127 * y + bow, .233 * y + 1.6 * bow, .388 * y, .904 * y, t, out a, out b);
        }
        if (near < 1)
        {
            double y = -.949 * x - .315 * z;
            level += (1 - near) * Waves(.034 * z, .127 * y, .233 * y, .388 * y, .904 * y, t, out double c, out double d);
            (a, b) = (Mix(c, a, near), Mix(d, b, near));
        }
        // A wave breaks once it is about as high as the water is deep.
        double height = Min(1.7 * energy, .154 + .408 * Max(0, depth));
        double runup = (.029 + .056 * b + .048 * a) * (1 - Smooth(0, .54, Abs(depth))) * Min(1, 2 * energy);
        return lee + level * height + runup;
    }

    private static double Waves(double side, double p, double q, double r, double s, double t, out double a, out double b)
    {
        a = Sin(p + .4 * side - 130 * t);
        b = Sin(q + 1.7 * side - 181 * t + 2.1);
        double c = Sin(r - 3.1 * side - 244 * t + 1.7), d = Sin(s + 5.3 * side - 356 * t + .4);
        return .51 * a + .275 * b + .14 * c + .066 * d + .165 * (a * a - .5);
    }
}
