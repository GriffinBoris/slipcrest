using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>The part of a tire between the moving bed and the free surface. All
/// lengths in metres. Center is relative to the hub and Volume is what the tire
/// displaces. Water meets the tread at the angle of the arc it is wet to, so
/// Nose and Ramp are the integrals of sin² and sin·cos along that arc: how much
/// of the speed the tread feels as drag and as lift. Lugs that turn push back
/// along the same Ramp, and once the hub is under, the top of the tire undoes the
/// work of its foot. Plan is the tread seen from below, one half of it, and Side
/// the wet flank with the edges of the lugs.</summary>
public readonly record struct WheelImmersion(double Height, double Volume, double Center,
    double Nose, double Ramp, double Plan, double Side)
{
    internal const double Density = 1000;
    // Machines are meant to sink. Of the outline of a tire, count only the rubber.
    private const double Solid = .1;
    // How deep a skin of water the lugs carry. How hard water resists a flat foot
    // that comes down on it and a flank that is pushed across it.
    private const double Lug = .016, Heave = .6, Keel = .28;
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
        double tread = width / (2 * radius);
        // However little of it is wet, the lugs carry a skin of water up with them.
        double skin = width * Lug * Min(1, (hi - lo) / (2 * Lug));
        double plan = width * (hi < 0 ? Sqrt(radius * radius - hi * hi) : radius);
        return new((hi - lo) * aspect, Solid * Max(0, area) * width, .5 * (hi + lo) * aspect,
            tread * circle + skin, tread * Max(0, lo * lo - hi * hi), plan,
            Max(0, circle - rim) * aspect + .15 * plan);
    }

    // Estimate how much of the trailing tire crosses the channel cleared by
    // the front. Water closes laterally at the shallow-water wave speed.
    public WheelImmersion InWake(double lead, double width, double rear, double offset, double seconds)
    {
        if (Height <= 0 || lead <= 0) return this;
        double overlap = Min(Min(width, rear), Max(0, .5 * (width + rear) - Abs(offset)));
        double missing = overlap / rear * Min(1, lead / Height);
        double fill = 1 - missing * Exp(-seconds * Sqrt(9.81 * lead) / (2 * width));
        return this with { Volume = fill * Volume, Nose = fill * Nose, Ramp = fill * Ramp, Plan = fill * Plan, Side = fill * Side };
    }

    // The pressure on the tread grows with the speed of the water and with how
    // squarely it strikes. A tire that stands deep meets it with a steep face and
    // is mostly held back, a fast one runs on the flat of its foot. The flank is a
    // rudder, with a side force that grows with speed and slip, and lugs that turn
    // faster than the water passes push like paddles. Weight is the share the
    // tire carries at rest.
    public WaterPush Push(in Skim skim, double along, double across, double sinking, double tread, double weight)
    {
        double flow = Sqrt(along * along + across * across + sinking * sinking);
        double q = .5 * Density * flow;
        // A sliding flank leans on the water and has to push the heap along.
        double lean = q * Keel * Side;
        double drag = q * (skim.Drag * Abs(along) * Nose + skim.Lift * Max(0, sinking) * Ramp) + .6 * lean * Abs(across);
        // Past a point the water parts and leaves a hole behind the tire.
        double limit = drag / (.75 * weight);
        drag /= Sqrt(1 + limit * limit);
        double over = tread - along;
        // Lugs are cut to pull. A tire that turns too slowly slips through.
        // What the rest of the wet arc churns up is lost.
        double shove = .5 * Density * skim.Paddle * over * Max(over, -.15 * over);
        return new(shove * Ramp - Sign(along) * drag, -lean * across,
            Buoyancy + q * skim.Lift * Abs(along) * Ramp, q * Heave * Plan, shove * (Ramp + .5 * Nose), drag);
    }
}

/// <summary>How a machine's tires meet the water, as shares of the dynamic
/// pressure: lift under the tread, drag on its face and thrust of the turning
/// lugs.</summary>
public readonly record struct Skim(double Lift, double Drag, double Paddle);

/// <summary>Force of the water on one tire in the wheel's own directions. It is
/// carried by Lift less Damping times the speed at which it rises. Load is what
/// the axle feels and Heap the part of Along that pushes water ahead.</summary>
public readonly record struct WaterPush(double Along, double Across, double Lift, double Damping, double Load, double Heap);
