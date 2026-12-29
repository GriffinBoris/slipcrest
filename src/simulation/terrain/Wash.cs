using static System.Math;

namespace Slipcrest.Simulation.Terrain;

/// <summary>Static water table over the evolving bed. All distances in metres.
/// Use contact height, including each rider's ruts. Never sample the GPU.</summary>
public readonly record struct Wash(double Mud, double Depth)
{
    public const int X = 12868, Z = 260, Level = 44, Radius = 148;
    public const double Aspect = 1.45;
    public static bool Contains(double x, double z)
    {
        double dx = x - X;
        if (Abs(dx) >= Radius) return false;
        double dz = (z - Z) * Aspect;
        return dx * dx + dz * dz < Radius * Radius;
    }

    public static Wash Sample(double x, double z, double bed)
    {
        if (bed >= Level + .73 || !Contains(x, z)) return default;

        double w = Clamp((Level + .73 - bed) / .68, 0, 1);
        return new(w * w * (3 - 2 * w), Max(0, Level - bed));
    }

    // Force per m/s of tangential velocity. Cd includes the relief from
    // wheel rotation and spray. Limit force by support on that wheel so
    // an unloaded tire cannot flip the bike at a high-speed entry.
    public double Resistance(double width, double radius, double speed, double load)
    {
        if (Depth <= 0 || speed <= 0) return 0;
        double area = width * Min(radius, Depth);
        return Min(.34 * load / speed, .5 * 1000 * .12 * area * speed);
    }
}
