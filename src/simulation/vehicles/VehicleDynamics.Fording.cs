using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    // The frame with the engine, the sump and the side panels in it is an open box
    // that widens from the skid plate up. The empty areas inside it flood, and Volume
    // is what is left. The tires displace water of their own. Clearance and Top are the
    // heights of the skid plate and of the engine above level ground.
    private readonly record struct Hull(double Clearance, double Top, double Width, double Volume);
    private static readonly Hull[] Hulls =
    [
        new(.31, 1.0293, .27, .028), new(.26, .8614, .53, .041), new(.33, .8541, .78, .078),
        new(.21, .7811, .49, .036), new(.35, .99718, 1.04, .11), new(.42, 1.25414, 1.48, .3)
    ];

    // How high above level ground a rider's head or the cage ends.
    private static readonly double[] Crowns = [1.72, 1.6, 1.51, 1.5, 1.835, 2.01];

    // The share of the weight carried by water in this tick.
    public double Buoyed { get; private set; }
    // How hard the water holds the machine back along its own length, and what the wind
    // and the tires before this one push along, both in newtons.
    private double _held, _ahead;
    // How the water moves over the ground and which way its surface faces. It
    // carries and strikes along that face.
    private Vector3 _current, _face = Vector3.Up, _shear;

    /// <summary>What waves tear at the seat with, gathered over the last quarter of a
    /// second, in metres a second.</summary>
    internal double Tug { get; private set; }

    /// <summary>How deep the frame hangs in water at this level.</summary>
    internal double Draft(double level) => level - Position.Y + Com - Hulls[_kind].Clearance;

    // Fore and aft give the water level at the two axles. The same pressure as on a
    // tire stops the box: at the end it goes with, along its side when it slides and
    // from below when it falls. It pushes through the water and never climbs onto it.
    private void Ford(double fore, double aft)
    {
        var hull = Hulls[_kind];
        var basis = Orientation;
        double half = .5 * FrameLength;
        for (int i = -1; i <= 1; i += 2)
        {
            var foot = Keel(basis, i);
            double level = i > 0 ? fore : aft, depth = Clamp(level - Position.Y - foot.Y, 0, FrameHeight);
            if (depth <= 0) continue;
            var point = foot + basis.Y * (float)(.5 * depth);
            var v = Velocity + Spin.Cross(point) - Stream(level - Position.Y - point.Y);
            double x = v.Dot(basis.X), z = v.Dot(basis.Z), full = depth / FrameHeight;
            double q = .5 * WheelImmersion.Density * WheelImmersion.Share * v.Length();
            double lift = full * (.5 * hull.Volume * WheelImmersion.Density * Gravity + q * half * hull.Width * Max(0, -v.Dot(_face)));
            double along = i * z > 0 ? q * Bow(depth) * z : 0;
            var force = _face * (float)lift - basis.X * (float)(q * half * depth * x) - basis.Z * (float)along;
            Force += force;
            Moment += point.Cross(force);
            Buoyed += lift;
            _held -= force.Dot(basis.Z);
        }
    }

    // Once water closes over the engine it draws less and less air. Halfway up the rider
    // it gets only enough to creep along the bottom.
    private double Snorkel(SandSimulation sand) => sand.Moist(Position.X, Position.Z, Position.Y) is { Depth: > 0 } wash
        ? 1 - .75 * Smooth(0, .5 * (Crowns[_kind] - Hulls[_kind].Top), wash.Surface - Position.Y + Com - Hulls[_kind].Top) : 1;

    // White water rolls over itself, so its top runs ahead of what is this far below it.
    private Vector3 Stream(double under) => _current + _shear * (float)Clamp(1 - under, -1.5, 1);

    // Only waves reach whoever sits above the frame: a bore closes around them or a
    // thrown lip lands on top. An open box as long and as wide as the body, about half
    // of it filled, takes the blow of both.
    private void Drench(SandSimulation sand, double fore, double aft)
    {
        var basis = Orientation;
        double half = .5 * (Crowns[_kind] - Hulls[_kind].Top);
        var seat = Position + basis.Y * (float)(Hulls[_kind].Top - Com + half);
        double tall = half * Abs(basis.Y.Y) + BodyRadius * Abs(basis.X.Y);
        var tear = Vector3.Zero;
        for (int i = -1; i <= 1; i += 2)
        {
            var at = seat + basis.Z * (float)(i * .5 * BodyReach);
            double top = at.Y + tall, low = at.Y - tall;
            void Take(double share, Vector3 water)
            {
                if (share <= 0) return;
                var arm = at - Position;
                var blow = basis.Transposed() * (water - Velocity - Spin.Cross(arm));
                blow *= (float)(.55 * .5 * WheelImmersion.Density * share * blow.Length() * BodyReach)
                    * new Vector3((float)(2 * half), (float)(2 * BodyRadius), (float)(2 * half * BodyRadius / BodyReach));
                var force = basis * blow;
                Force += force;
                Moment += arm.Cross(force);
                tear += blow;
            }
            double level = i > 0 ? fore : aft;
            Take(Min(1, (level - low) / (2 * tall)), Stream(level - at.Y));
            if (sand.WaterJet(at) is { Share: > 0 } jet) Take(jet.Share, jet.Motion);
            var lip = sand.WaterLip(at.X, at.Z);
            if (lip.Thick <= 0) continue;
            var ashore = Island.Ashore(at.X, at.Z) * (float)lip.Carry;
            Take((Min(top, lip.Level + .5 * lip.Thick) - Max(low, lip.Level - .5 * lip.Thick)) / (2 * tall),
                new(ashore.X, (float)-lip.Drop, ashore.Y));
        }
        Tug = (Tug + tear.Length() / Mass * _dt) * Exp(-4 * _dt);
    }

    private double FrameLength => .66 * Wheelbase;
    private double FrameHeight => Hulls[_kind].Top - Hulls[_kind].Clearance;
    // What the frame shows to the water ahead, in square metres.
    private double Bow(double depth) => .5 * Hulls[_kind].Width * depth * Min(1, depth / FrameHeight);

    // The middle of the skid plate under the front half of the frame or the rear.
    private Vector3 Keel(Basis basis, int half) =>
        basis.Z * (float)(half * FrameLength * .5) - basis.Y * (float)(Com - Hulls[_kind].Clearance);
}
