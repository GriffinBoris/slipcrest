using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;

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

    private void Ford(Vector3 position, Basis basis, Vector3 velocity, Vector3 spin, double seconds)
    {
        var hull = Hulls[_kind];
        double d = Com - hull.Clearance;
        double length = .48 * Wheelbase;
        double height = .46 * Com + d;
        for (int i = -1; i <= 1; i += 2)
        {
            var foot = basis.Z * (float)(i * length * .5) - basis.Y * (float)d;
            var p = position + foot;
            double depth = Clamp(Surf.Level(p.X, p.Z, seconds) - p.Y, 0, height);
            if (depth <= 0) continue;
            var point = foot + basis.Y * (float)(.5 * depth);
            var v = velocity + spin.Cross(point);
            // Dynamic pressure on the foreshortened frontal area. Integrate
            // each drag term implicitly so a fast landing cannot reverse v.
            double x = v.Dot(basis.X), z = v.Dot(basis.Z);
            double speed = Sqrt(x * x + z * z);
            double area = (hull.Width * Abs(z) + length * Abs(x)) / Max(.01, speed);
            double drag = 500 * .53 * .5 * depth * area * speed;
            double heave = 500 * .39 * length * hull.Width * Min(1, depth / .15) * Abs(v.Y);
            double staticLift = 9810 * .5 * hull.Volume * (depth / height);
            var force = new Vector3(v.X, 0, v.Z) * (float)(-drag / (1 + 2 * _dt * drag / _mass));
            force.Y = (float)(staticLift - v.Y * heave / (1 + 2 * _dt * heave / _mass));
            Force += force;
            Moment += point.Cross(force);
        }
    }
}
