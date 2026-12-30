using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Weather;

/// <summary>Rain retained in the surface layer (mm) and standing above it (m).</summary>
public readonly record struct Wetness(double Water, double Puddle);

public readonly record struct Soil(double DrainSeconds, double CapacityMm)
{
    // In cover.bin order. Mix the parameters once when sampling the ground.
    private static readonly Soil[] Table =
    [
        new(95, 1.6), new(410, .95), new(320, 1.1), new(590, .48),
        new(35, .22), new(60, .38), new(185, .35), new(75, .85)
    ];

    public static ReadOnlySpan<Soil> Materials => Table;

    public Wetness At(double x, double z, double seconds, long seed)
    {
        double water = Rain.Stored(x, z, seconds, seed, DrainSeconds);
        return new(Min(water, CapacityMm), Max(0, water - CapacityMm) * .001);
    }
}

public readonly record struct StreamWater(double Level, double Depth, double X, double Z);

/// <summary>Sample once per tick. Three rain gauges per catchment stand
/// for the headwaters and the two sides of the valley.</summary>
public readonly record struct Runoff(double Fern, double Feeder, double Slots)
{
    public const double WarningSeconds = 40;

    // Even the fastest catchment has more travel time than this forecast.
    public static Runoff Warning(double seconds, long seed) => At(seconds + WarningSeconds, seed);

    public static Runoff At(double seconds, long seed)
    {
        double River(double x, double z) => Rain.Stored(x, z, seconds - 65, seed, 305, 78);
        double Flash(double x, double z) => Rain.Stored(x, z, seconds - 52, seed, 100, 22);
        double fern = (River(-980, -120) + River(-620, -260) + River(-520, -510)) / 3;
        double feeder = (River(-1120, -820) + River(-850, -900) + River(-680, -590)) / 3;
        double slots = (Flash(-450, 1580) + Flash(100, 1360) + Flash(680, 1570)) / 3;
        return new(Smooth(0, 1.45, fern), Smooth(0, 1.45, feeder), Smooth(.38, 1.1, slots));
    }

    // The tributary approaches from the northwest. Blend both catchments
    // downstream of their meeting, including through the bends at the fork.
    public double Stage(double x, double z)
    {
        double upper = Mix(Feeder, Fern, Smooth(-90, 90, z + 570 + .55 * (x + 480)));
        return Mix(upper, .6 * Fern + .4 * Feeder, Smooth(-60, 120, x + 480));
    }

    /// <summary>Pass the filtered nonzero water.bin level and signed flow.
    /// A lake has no flow. The channel survey includes the high banks.</summary>
    public StreamWater Channel(double x, double z, double bed, double level, double flowX, double flowZ)
    {
        if (flowX == 0 && flowZ == 0) return new(level, Max(0, level - bed), 0, 0);
        double stage = Stage(x, z);
        // Stay inside the survey's 80 cm bank allowance. Leave a shallow
        // rideable thread in the centre when the catchment dries out.
        level += Mix(-.78, .58, stage);
        double depth = Max(0, level - bed);
        double scale = Mix(.24, 1.55, stage) * Smooth(0, .32, depth);
        return new(level, depth, scale * flowX, scale * flowZ);
    }

    /// <summary>slots.bin carries the wetted floor share and downstream unit vector.</summary>
    public StreamWater Canyon(double bed, double share, double dx, double dz)
    {
        double depth = .72 * Slots * share;
        double speed = 4.8 * Smooth(0, .55, depth);
        return new(bed + depth, depth, dx * speed, dz * speed);
    }
}
