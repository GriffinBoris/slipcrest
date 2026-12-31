using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    // The empty areas inside the frame flood. Approximate the submerged
    // engine, sump and side panels as two porous half hulls. The enclosed
    // volumes exclude tires, which already displace water independently.
    // Brace is the share of a nose dive that somebody hanging back can hold.
    private readonly record struct Hull(double Clearance, double Width, double Volume, double Brace);
    private static readonly Hull[] Hulls =
    [
        new(.31, .27, .028, .65), new(.26, .53, .041, .4), new(.33, .78, .078, 0),
        new(.21, .49, .036, .4), new(.35, 1.04, .11, 0), new(.42, 1.48, .3, 0)
    ];

    // How high above level ground a rider's head or the cage ends.
    private static readonly double[] Crowns = [1.72, 1.6, 1.51, 1.5, 1.835, 2.01];

    // What an open tread makes of the water. Weight, tire size and engine decide
    // the rest: how fast each machine has to go to get on top and what it costs
    // to stay there.
    private static readonly Skim[] Skims =
    [
        new(.46, .22, .9), new(.24, .16, .75), new(.21, .15, .75),
        new(.25, .16, .7), new(.22, .16, .85), new(.32, .2, 1.1)
    ];

    // The share of the weight carried by water in this tick.
    public double Buoyed { get; private set; }
    // How the water moves over the ground and which way its surface faces. It
    // carries and strikes along that face.
    private Vector3 _current, _face = Vector3.Up, _shear;

    /// <summary>What waves tear at the seat with, gathered over the last quarter of a
    /// second, in metres a second.</summary>
    internal double Tug { get; private set; }

    /// <summary>How deep the frame hangs in water at this level.</summary>
    internal double Draft(double level) => level - Position.Y + Com - Hulls[_kind].Clearance;

    // Whoever sits in the open slides back and pushes against the bars as the
    // water takes hold. That holds the nose up a little.
    private Vector3 Braced(Vector3 lever, Vector3 force, Basis basis)
    {
        double dive = lever.Y * (force.X * basis.Z.X + force.Z * basis.Z.Z);
        return lever.Cross(force) - basis.X * (float)(Hulls[_kind].Brace * Max(0, dive));
    }

    // Fore and aft give the water level at the two axles. The frame is an open
    // cage that ploughs: a blunt body in the water, a keel when it slides, and a
    // skid plate that rides up on the water at speed, nose first.
    private void Ford(Basis basis, Vector3 position, Vector3 velocity, Vector3 spin, double fore, double aft)
    {
        var hull = Hulls[_kind];
        for (int i = -1; i <= 1; i += 2)
        {
            var foot = Keel(basis, i);
            double level = i > 0 ? fore : aft, depth = Clamp(level - position.Y - foot.Y, 0, FrameHeight);
            if (depth <= 0) continue;
            var point = foot + basis.Y * (float)(.5 * depth);
            var v = velocity + spin.Cross(point) - Stream(level - position.Y - point.Y);
            double x = v.Dot(basis.X), z = v.Dot(basis.Z), sinking = -v.Dot(_face);
            var (plate, rake, along) = Plough(depth, i, basis, v, _face);
            double lift = .5 * hull.Volume * WheelImmersion.Density * Gravity * depth / FrameHeight;
            lift += plate * Max(0, Abs(z) * rake + sinking / (1 + 4 * _dt * plate / _mass));
            double across = .5 * WheelImmersion.Density * v.Length() * .44 * FrameLength * depth;
            along /= 1 + 2 * _dt * along / _mass;
            across /= 1 + 2 * _dt * across / _mass;
            var force = _face * (float)lift - basis.X * (float)(across * x) - basis.Z * (float)(along * z);
            Force += force;
            Moment += Braced(point, force, basis);
            Buoyed += lift;
        }
    }

    // White water rolls over itself, so its top runs ahead of what is this far below it.
    private Vector3 Stream(double under) => _current + _shear * (float)Clamp(1 - under, -1.5, 1);

    // Only waves reach whoever sits above the frame: a bore closes around them or a
    // thrown lip lands on top. An open box as long and as wide as the body, about half
    // of it filled, takes the blow of both.
    private void Drench(SandSimulation sand, Basis basis, Vector3 position, Vector3 velocity, Vector3 spin, double fore, double aft)
    {
        double half = .5 * (Crowns[_kind] - 1.46 * Com);
        var seat = position + basis.Y * (float)(.46 * Com + half);
        double tall = half * Abs(basis.Y.Y) + BodyRadius * Abs(basis.X.Y);
        var tear = Vector3.Zero;
        for (int i = -1; i <= 1; i += 2)
        {
            var at = seat + basis.Z * (float)(i * .5 * BodyReach);
            double top = at.Y + tall, low = at.Y - tall;
            void Take(double share, Vector3 water)
            {
                if (share <= 0) return;
                var arm = at - position;
                var blow = basis.Transposed() * (water - velocity - spin.Cross(arm));
                blow *= (float)(.55 * .5 * WheelImmersion.Density * share * blow.Length() * BodyReach)
                    * new Vector3((float)(2 * half), (float)(2 * BodyRadius), (float)(2 * half * BodyRadius / BodyReach));
                var force = basis * blow;
                Force += force;
                Moment += arm.Cross(force);
                tear += blow;
            }
            double level = i > 0 ? fore : aft;
            Take(Min(1, (level - low) / (2 * tall)), Stream(level - at.Y));
            var lip = sand.WaterLip(at.X, at.Z);
            if (lip.Thick <= 0) continue;
            var ashore = Island.Ashore(at.X, at.Z) * (float)lip.Carry;
            Take((Min(top, lip.Level + .5 * lip.Thick) - Max(low, lip.Level - .5 * lip.Thick)) / (2 * tall),
                new(ashore.X, (float)-lip.Drop, ashore.Y));
        }
        Tug = (Tug + tear.Length() / Mass * _dt) * Exp(-4 * _dt);
    }

    private double FrameLength => .66 * Wheelbase;
    // From the skid plate to the top of the engine.
    private double FrameHeight => 1.46 * Com - Hulls[_kind].Clearance;

    // The middle of the skid plate under the front half of the frame or the rear.
    private Vector3 Keel(Basis basis, int half) =>
        basis.Z * (float)(half * FrameLength * .5) - basis.Y * (float)(Com - Hulls[_kind].Clearance);

    // How hard the water presses on that plate, how steeply the plate meets it and
    // the drag of all of it, per metre a second.
    private (double Plate, double Rake, double Drag) Plough(double depth, int half, Basis basis, Vector3 motion, Vector3 face)
    {
        double width = Hulls[_kind].Width, q = .5 * WheelImmersion.Density * motion.Length();
        double plate = q * .16 * FrameLength * width * Min(1, depth / .3);
        // The nose curves up, so the deeper it goes the steeper it meets the water.
        double rake = Clamp((half > 0 ? .35 + depth : .1) + basis.Z.Dot(face), 0, .7);
        // It enters with the low and narrow parts first. The blunt ones follow by degrees.
        return (plate, rake, q * .1 * width * depth * Min(1, depth / FrameHeight) + plate * rake * rake);
    }
}
