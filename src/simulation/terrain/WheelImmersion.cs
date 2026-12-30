using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>The tire volume and projected areas between the moving bed and
/// the free surface. All lengths in metres. Center is relative to the hub.
/// Plan is the wet tread ahead of the hub, seen from above.</summary>
public readonly record struct WheelImmersion(double Height, double Volume, double Center,
    double Front, double Side, double Plan)
{
    public double Fraction { get; init; } = 1;
    private const double Density = 1000;
    public double Buoyancy => Density * 9.81 * Volume;

    // Exact area of a disc below ordinate y, measured from its centre.
    private static double Segment(double r, double y)
    {
        if (y <= -r) return 0;
        if (y >= r) return PI * r * r;
        return r * r * Acos(-y / r) + y * Sqrt(Max(0, r * r - y * y));
    }

    private static double Band(double radius, double low, double high) =>
        Segment(radius, high) - Segment(radius, low);

    private static double Span(double radius, double low, double high) =>
        Max(0, Min(radius, high) - Max(-radius, low));

    // Approximate the rounded shoulders with the area-weighted widths of
    // the casing, shoulder and tread bands in mx450.py and motorsport.py.
    // The lugs have open spaces and the spoke cavity fills freely.
    public static WheelImmersion Measure(double depth, double hubY, double radius, double width,
        bool bike, double axleY = 0, double level = Wash.Level)
    {
        if (depth <= 0) return default;
        double flank = .5 * width / radius;
        // Match the projected vertical extent as a wheel leans. Scale the
        // water slab into upright coordinates, preserving enclosed volume.
        double aspect = Sqrt(Max(flank * flank, 1 - (1 - flank * flank) * axleY * axleY));
        double top = (level - hubY) / aspect;
        double hi = Min(radius, top), lo = Max(-radius, top - depth / aspect);
        if (hi <= lo) return default;

        double bead = (bike ? .627 : .411) * radius;
        double shoulder = (bike ? .862 : .832) * radius;
        double crown = (bike ? .942 : .923) * radius;
        double casingWidth = bike ? .945 : .932;
        double shoulderWidth = bike ? .563 : .696;
        double treadWidth = bike ? .18 : .24;
        double rim = Band(bead, lo, hi);
        double circle = Band(radius, lo, hi);
        double area = (casingWidth - shoulderWidth) * Band(shoulder, lo, hi)
                    + (shoulderWidth - treadWidth) * Band(crown, lo, hi)
                    + treadWidth * circle - casingWidth * rim;
        double face = (casingWidth - shoulderWidth) * Span(shoulder, lo, hi)
                    + (shoulderWidth - treadWidth) * Span(crown, lo, hi)
                    + treadWidth * (hi - lo);
        // The tread ahead of the hub planes on the water. Above the hub it
        // turns back, so a drowned tire has no lift left.
        double chord = Sqrt(Max(0, radius * radius - hi * hi));
        return new((hi - lo) * aspect, Max(0, area) * width, .5 * (hi + lo) * aspect,
            width * face, Max(0, circle - rim) * aspect, chord * width * face / (hi - lo));
    }

    // Estimate how much of the trailing tire crosses the channel cleared by
    // the front. Water closes laterally at the shallow-water wave speed.
    public WheelImmersion InWake(double lead, double width, double rear, double offset, double seconds)
    {
        if (Height <= 0 || lead <= 0) return this;
        double overlap = Min(Min(width, rear), Max(0, .5 * (width + rear) - Abs(offset)));
        double missing = overlap / rear * Min(1, lead / Height);
        double fill = 1 - missing * Exp(-seconds * Sqrt(9.81 * lead) / (2 * width));
        return this with { Fraction = fill, Volume = fill * Volume, Front = fill * Front, Side = fill * Side, Plan = fill * Plan };
    }

    // Water thrown forward and down by the sloping tread at the waterline. The
    // pressure follows the speed into that slope, so the same term slows a
    // wading wheel, softens a landing and carries a fast tire on the surface.
    // Sinking counts double, which stops a skimming machine from bouncing.
    // A tread turning faster or slower than the water pushes like a paddle.
    // Use static wheel share to round off impacts at speed.
    public WaterPush Push(in Skim skim, double along, double across, double vertical, double tread, double share)
    {
        double flow = Sqrt(along * along + across * across);
        double speed = Sqrt(flow * flow + vertical * vertical);
        double level = Sqrt(Front * Front + Plan * Plan);
        if (level <= 0) return default;
        double rise = Front / level, flat = Plan / level;
        double into = flow * rise - 2 * vertical * flat;
        // A deep, narrow tire parts the water instead of riding on it.
        double parted = 1 - .7 * Smooth(.4, .8, rise);
        double pressure = .5 * Density * skim.Lift * parted * speed * into;
        // Rising out of the water, only a weak suction holds the tire back.
        if (into < 0) pressure *= .3;
        pressure /= 1 + Abs(pressure) * level / (3.2 * share);
        // Past a point the splash sheds, so no depth stops a wheel dead.
        double drag = Max(0, pressure) * Front * skim.Drag;
        drag /= (1 + drag / (.6 * share)) * Max(.01, flow);
        double side = .5 * Density * skim.Keel * Side * flow;
        side /= 1 + side * Abs(across) / (.6 * share);
        double over = tread - along;
        double thrust = .5 * Density * skim.Paddle * level * over * Abs(over);
        thrust /= 1 + Abs(thrust) / (.55 * share);
        return new(thrust - drag * along, -(drag + side) * across, pressure * Plan, thrust);
    }
}

/// <summary>How a machine's tires meet the water: pressure under the tread,
/// the part of it felt as drag, side grip of the flank and thrust of the
/// spinning lugs.</summary>
public readonly record struct Skim(double Lift, double Drag, double Keel, double Paddle);

/// <summary>Force of the water on one tire in the wheel's own directions, with
/// the thrust that also loads the axle.</summary>
public readonly record struct WaterPush(double Along, double Across, double Vertical, double Thrust);
