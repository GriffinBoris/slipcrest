using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>The part of a tire between the moving bed and the free surface. All
/// lengths in metres. Center is relative to the hub and Volume is what the tire
/// displaces. Nose, Ramp and Foot sum sin², sin·cos and cos² along the wet arc
/// of the casing: what it shows to the water ahead, how much of that lifts it, and
/// what it shows to the water below. Side is the wet flank with the edges of
/// the lugs. Free is how little the bed below matters, from 0 for a film of water to 1
/// for deep water.</summary>
public readonly record struct WheelImmersion(double Height, double Volume, double Center,
    double Nose, double Ramp, double Foot, double Side, double Free)
{
    internal const double Density = 1000;
    // Water that can get out of the way presses half as hard as water that is
    // stopped dead, on a casing and on a frame. A flank it has to climb around
    // takes a little less.
    internal const double Share = .5;
    private const double Keel = .4;
    // From this depth on water does not feel the bed.
    private const double Deep = .6;
    // Machines are meant to sink. Of the outline of a tire, count only the rubber.
    private const double Solid = .1;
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

    // Approximate the rounded shoulders with the area-weighted widths of
    // the casing, shoulder and tread bands in mx450.py and motorsport.py.
    // The lugs have open spaces and the spoke cavity fills freely.
    public static WheelImmersion Measure(double depth, double hubY, double radius, double width,
        bool bike, double axleY = 0, double level = 0)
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
        double circle = Band(radius, lo, hi), casing = Segment(crown, hi);
        double area = (casingWidth - shoulderWidth) * Band(shoulder, lo, hi)
                    + (shoulderWidth - treadWidth) * (casing - Segment(crown, lo))
                    + treadWidth * circle - casingWidth * rim;
        // Open lugs let the water through to the casing, and above the hub it has
        // already been thrown aside.
        double hub = Clamp(-hi / crown, 0, 1), rise = Sqrt(1 - hub * hub);
        double nose = hub > 0 ? casing / (crown * crown) : PI / 2;
        double half = .5 * width * radius * (hi - lo) / (hi + radius), near = Max(0, 1 - depth / Deep);
        return new((hi - lo) * aspect, Solid * Max(0, area) * width, .5 * (hi + lo) * aspect,
            half * nose, half * rise * rise, half * (nose + 2 * hub * rise),
            Max(0, circle - rim) * aspect + .15 * width * radius * rise, 1 - near * near);
    }

    // Estimate how much of the trailing tire crosses the channel cleared by
    // the front. Water closes laterally at the shallow-water wave speed.
    public WheelImmersion InWake(double lead, double width, double rear, double offset, double seconds)
    {
        if (Height <= 0 || lead <= 0) return this;
        double overlap = Min(Min(width, rear), Max(0, .5 * (width + rear) - Abs(offset)));
        double missing = overlap / rear * Min(1, lead / Height);
        double fill = 1 - missing * Exp(-seconds * Sqrt(9.81 * lead) / (2 * width));
        return this with { Volume = fill * Volume, Nose = fill * Nose, Ramp = fill * Ramp, Foot = fill * Foot, Side = fill * Side };
    }

    // Water presses on the casing by how fast the casing comes at it, straight
    // through the hub. So it is one pressure that holds a tire back, carries it
    // while it moves and takes its fall. A fall has to set all the water under the
    // tire moving at once, and that strikes three times as hard.
    // Thin water over a near bed is thrown aside before it presses like that, so the
    // tire stays on the ground and keeps its grip. This goes by the depth of the water
    // and not of the tire, or a machine that skims over the deep would gain from it.
    public WaterPush Push(double along, double across, double sinking)
    {
        double q = .5 * Density * Free * Sqrt(along * along + across * across + sinking * sinking);
        return new(Share * q * Max(0, Abs(along) * Nose + sinking * Ramp), -Keel * q * Side * across,
            Buoyancy + Share * q * Abs(along) * Ramp, 3 * Share * q * Foot);
    }
}

/// <summary>Force of the water on one tire in newtons. Heap is what the tire pushes
/// ahead of itself, against its motion, and Across what its flank leans on, to the
/// left. It is carried by Lift less Damping times the speed at which it rises.
/// Thrust is what the lugs throw behind them.</summary>
public readonly record struct WaterPush(double Heap, double Across, double Lift, double Damping, double Thrust = 0);
