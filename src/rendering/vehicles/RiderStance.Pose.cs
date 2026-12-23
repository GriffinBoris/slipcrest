using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Math;

namespace Slipcrest.Rendering.Vehicles;

public partial class RiderStance
{
    internal readonly record struct Limbs(Node3D Sleeve, Node3D Forearm, Node3D Palm, Node3D Thigh, Node3D Boot, Node3D Sole);
    internal Node3D Pilot { get; private set; } = null!;
    internal Node3D Jacket { get; private set; } = null!;
    internal Node3D Head { get; private set; } = null!;
    internal readonly Limbs[] Sides = new Limbs[2];
    private readonly Vector3[] _grips = new Vector3[2];
    private Basis _restInverse;
    private Vector3 _cab;
    public float GripError { get; private set; }
    public float PegError { get; private set; }

    // Resolve imported mesh names once. Both the attached and released
    // poses use these nodes so the transition keeps the exact live pose.
    public void Bind(Node3D pilot, Godot.Collections.Dictionary joints, Basis rest,
        Vector3 left, Vector3 right, Vector3 cabShift)
    {
        Node3D Part(string name) => joints[name].As<Node3D>();
        Pilot = pilot;
        Jacket = Part("Jacket");
        Head = Part("Helmet");
        for (int k = 0; k < 2; k++)
        {
            string side = k == 0 ? "L" : "R";
            Sides[k] = new(Part("Sleeve" + side), Part("GloveSleeve" + side), Part("Grip" + side),
                Part("Pants" + side), Part("Boot" + side), Part("Sole" + side));
        }
        _restInverse = rest.Inverse();
        _grips[0] = left;
        _grips[1] = right;
        _cab = cabShift;
    }

    internal static void Segment(Node3D node, Vector3 from, Vector3 to, float span, Vector3 forward)
    {
        var y = to.DirectionTo(from);
        var x = y.Cross(forward).Normalized();
        if (x.LengthSquared() < .5f) x = y.Cross(Vector3.Right).Normalized();
        node.Transform = new(new Basis(x, y * (from.DistanceTo(to) / span), x.Cross(y)), from);
    }

    private static Vector3 Bend(Vector3 a, Vector3 b, Vector3 pole, double l1, double l2)
    {
        var axis = a.DirectionTo(b);
        double length = Max(.01, a.DistanceTo(b));
        double t = (length * length + l1 * l1 - l2 * l2) / (2 * length);
        return a + axis * (float)t + pole.Slide(axis).Normalized() * (float)Sqrt(Max(.0001, l1 * l1 - t * t));
    }

    private Basis LeanToGrips(Basis chest, Vector3 seat, Transform3D bar)
    {
        const double reach = .568;
        for (int iteration = 0; iteration < 2; iteration++)
        {
            for (int k = 0; k < 2; k++)
            {
                var arm = chest * new Vector3(k == 0 ? .179f : -.179f, .439f, 0);
                var grip = bar * _grips[k] - seat;
                if (arm.DistanceSquaredTo(grip) <= reach * reach) continue;
                double cosine = (arm.LengthSquared() + grip.LengthSquared() - reach * reach) /
                    (2 * arm.Length() * Max(.001, grip.Length()));
                double swing = arm.AngleTo(grip) - Acos(Clamp(cosine, -1, 1));
                chest = new Basis(arm.Cross(grip).Normalized(), (float)swing) * chest;
            }
        }
        return chest;
    }

    public void Pose(VehicleDynamics m, SandSimulation sand, double compression, Transform3D bar)
    {
        Sample(m, sand, compression);
        var peg = m.Kind switch
        {
            0 => new Vector3(.179f, .413f, -.153f),
            3 => new Vector3(.264f, .332f, -.055f),
            _ => new Vector3(.247f, .316f, -.086f)
        };
        var seat = m.Caged ? new Vector3(0, .625f, -.145f) + _cab : Hips(m, peg);
        var chest = LeanToGrips(Shoulders(m), seat, bar);
        Jacket.Transform = new(chest, seat);
        Head.Transform = Helmet(m, chest, seat);
        var barRotation = bar.Basis * _restInverse;
        GripError = PegError = 0;
        for (int k = 0; k < 2; k++)
        {
            ref readonly var side = ref Sides[k];
            int s = k == 0 ? 1 : -1;
            var shoulder = seat + chest * new Vector3(s * .179f, .439f, 0);
            var grip = bar * _grips[k];
            var pole = new Vector3(s * .74f, -.94f, -.79f);
            if (!m.Caged)
            {
                double outer = Max(0, -s * _outside);
                double brace = Clamp(m.Tuck + _catch + Prepare + _brace * .7, 0, 1);
                pole = new((float)(s * (1 + .32 * brace + .14 * outer)), (float)(-.64 + .55 * brace + .24 * outer), -.92f);
            }
            var elbow = Bend(shoulder, grip, pole, .31, .263);
            Segment(side.Sleeve, shoulder, elbow, .31f, Vector3.Back);
            // A moving pole prevents the elbow pad flipping at steering lock.
            Segment(side.Forearm, elbow, grip, .263f, shoulder - elbow);
            var palm = barRotation;
            if (!m.Caged && k == 1) palm *= new Basis(Vector3.Right, (float)(-.27 * Max(0, m.Throttle)));
            side.Palm.Transform = new(palm, grip);
            GripError = Max(GripError, (side.Forearm.Transform * (Vector3.Down * .263f)).DistanceTo(grip));

            var hip = seat + new Vector3(.102f * s, 0, 0);
            var ankle = new Vector3(peg.X * s, peg.Y, peg.Z);
            pole = new((float)(((m.Quad ? .21 : .13) + .20 * Max(0, s * _outside)) * s), 0, 1);
            if (m.Caged)
            {
                ankle = new Vector3(.113f * s, .496f, .392f) + _cab;
                pole = new(.01f * s, 1, .36f);
            }
            var knee = Bend(hip, ankle, pole, .402, .392);
            Segment(side.Thigh, hip, knee, .402f, Vector3.Back);
            Segment(side.Boot, knee, ankle, .392f, Vector3.Back);
            side.Sole.Position = ankle;
            PegError = Max(PegError, (side.Boot.Transform * (Vector3.Down * .392f)).DistanceTo(ankle));
        }
    }

    public void Reattach()
    {
        Pilot.TopLevel = false;
        Pilot.Transform = Transform3D.Identity;
        foreach (var side in Sides) side.Sole.Basis = Basis.Identity;
    }
}
