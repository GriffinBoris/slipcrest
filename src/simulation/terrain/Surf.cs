using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>Directional gravity waves over a stationary shelf. The same
/// four components determine water levels in the wheel and ocean shaders.</summary>
internal static class Surf
{
    internal const double Period = 720;

    // Frequencies close to sqrt(g k), snapped to complete cycles over a
    // sky period. Compress the approaching fronts over the shoals and
    // limit the height in shallow water. The last term is shore run-up.
    internal static double Elevation(double x, double z, double h, double inland, double seconds)
    {
        double t = seconds % Period * (Tau / Period);
        double energy = 1 - Smooth(5, 64, inland);
        double lee = .009 * Sin(.61 * x + 1.18 * z - 328 * t) + .005 * Sin(-1.2 * x + 2.3 * z - 446 * t);
        if (energy <= 0) return lee;
        var exposure = Coast.Exposure(x, z);
        energy *= exposure.Y;
        double bend = Max(0, inland + 92);
        double y = z + 2580 + .00251 * bend * bend;
        double phase = -.034 * x + .127 * y - 130 * t;
        double a = Sin(phase);
        double b = Sin(.090 * x + .233 * y - 181 * t + 2.1);
        double c = Sin(-.248 * x + .388 * y - 244 * t + 1.7);
        double d = Sin(.387 * x + .904 * y - 356 * t + .4);
        double level = .51 * a + .275 * b + .14 * c + .066 * d + .165 * (a * a - .5);
        // A short secondary crest returns from the bench. The amplitude
        // and the effective phase lag are local approximations.
        if (exposure.X < 16) level += .167 * (1 - Smooth(.2, 16, exposure.X)) * Sin(phase + .39 * exposure.X);
        double limit = Min(1, .154 + .408 * Max(0, -h));
        double runup = (.029 + .056 * b + .048 * a) * (1 - Smooth(0, .54, Abs(h)));
        return Mix(lee, level * limit + runup, energy);
    }

    internal static double Waterline(double x, double z, double seconds, bool flooded)
    {
        if (z < Coast.Blend) return Level(x, z, seconds);
        return flooded && Wash.Contains(x, z) ? Wash.Level : double.NegativeInfinity;
    }

    // How fast the water comes up under something that moves across the waves.
    internal static double Rise(double x, double z, double vx, double vz, double seconds)
    {
        const double ahead = .04;
        return (Level(x + vx * ahead, z + vz * ahead, seconds + ahead) - Level(x, z, seconds)) / ahead;
    }

    internal static double Level(double x, double z, double seconds) =>
        Elevation(x, z, Coast.Height(x, z), Coast.Sample(x, z).Y, seconds);
}
