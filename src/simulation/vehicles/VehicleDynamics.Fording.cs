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
    private readonly record struct Hull(double Clearance, double Width, double Volume);
    private static readonly Hull[] Hulls =
    [
        new(.31, .27, .043), new(.26, .53, .063), new(.33, .78, .121),
        new(.21, .49, .056), new(.35, 1.04, .173), new(.42, 1.48, .46)
    ];

    // Lift sets the speed at which each machine rises onto the water. Drag and
    // Paddle decide how long the driven wheels can hold it there.
    private static readonly Skim[] Skims =
    [
        new(2.2, 1, .6, .55), new(1.2, 1.05, 1.1, .35), new(1.5, 1.1, 1.3, .24),
        new(1.1, 1, 1.1, .35), new(1.4, 1.05, 1.3, .28), new(1.4, 1.05, 1.2, .28)
    ];

    // The share of the weight carried by water in this tick.
    public double Buoyed { get; private set; }
    // The speed at which the water surface comes up under the machine.
    private double _swell;
    // How the water moves over the ground.
    private Vector3 _current;

    /// <summary>How deep the frame hangs in water at this level.</summary>
    internal double Draft(double level) => level - Position.Y + Com - Hulls[_kind].Clearance;

    // The rider sits back against the drag, so it cannot trip the machine.
    private static Vector3 Braced(Vector3 lever, Vector3 force, Basis basis)
    {
        double dive = lever.Y * (force.X * basis.Z.X + force.Z * basis.Z.Z);
        return lever.Cross(force) - basis.X * (float)(.75 * Max(0, dive));
    }

    // Fore and aft give the water level at the two axles.
    private void Ford(Basis basis, Vector3 position, Vector3 velocity, Vector3 spin, double fore, double aft)
    {
        var hull = Hulls[_kind];
        double d = Com - hull.Clearance;
        double length = .48 * Wheelbase;
        double height = .46 * Com + d;
        for (int i = -1; i <= 1; i += 2)
        {
            var foot = basis.Z * (float)(i * length * .5) - basis.Y * (float)d;
            double depth = Clamp((i > 0 ? fore : aft) - position.Y - foot.Y, 0, height);
            if (depth <= 0) continue;
            var point = foot + basis.Y * (float)(.5 * depth);
            var v = velocity + spin.Cross(point) - _current;
            double x = v.Dot(basis.X), z = v.Dot(basis.Z);
            double speed = Sqrt(x * x + z * z);
            // Dynamic pressure on the foreshortened frontal area. Integrate
            // each drag term implicitly so a fast landing cannot reverse v.
            double area = (hull.Width * Abs(z) + length * Abs(x)) / Max(.01, speed);
            double drag = 500 * .4 * .5 * depth * area * speed;
            drag /= 1 + drag * speed / (.45 * _mass * 9.81);
            // The skid plate rides up on the water at speed, nose first.
            double wet = length * hull.Width * Min(1, depth / .15);
            double rake = Max(.1, (i > 0 ? .3 : .12) + basis.Z.Y);
            double plate = 500 * .3 * wet * z * z * rake;
            plate /= 1 + plate / (_mass * 9.81);
            double fall = v.Y - _swell;
            double heave = 500 * 1.4 * wet * Abs(fall) + 500 * .3 * wet * Abs(z);
            double lift = 9810 * .5 * hull.Volume * (depth / height) + plate;
            var force = new Vector3(v.X, 0, v.Z) * (float)(-drag / (1 + 2 * _dt * drag / _mass));
            force.Y = (float)(lift - fall * heave / (1 + 2 * _dt * heave / _mass));
            Force += force;
            Moment += Braced(point, force, basis);
            Buoyed += force.Y;
        }
        // The flooded frame drags through the water as it turns and sinks level.
        // The rider keeps the nose up for as long as the water carries it.
        double under = Clamp((.5 * (fore + aft) - position.Y + d) / height, 0, 1);
        double level = Max(under, .7 * Clamp(Buoyed / (_mass * 9.81), 0, 1));
        var local = basis.Transposed() * spin;
        Moment += basis * (Inertia * new Vector3((float)(level * (basis.Z.Y * 30 - local.X * 9)),
            (float)(-under * local.Y * 1.5), (float)(under * (-basis.X.Y * 6 - local.Z * 3))));
    }
}
