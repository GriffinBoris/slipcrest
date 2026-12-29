using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    private readonly record struct Stop(Vector3 Arm, Vector3 Normal, double Depth);
    private readonly Stop[] _stops = new Stop[4];
    private int _stopCount;
    public Vector3 Velocity { get; set; }
    public Vector3 Spin { get; set; }
    public Vector2 AirHold { get; set; }
    public double Carve { get; set; }

    public void BumpStop(Vector3 arm, Vector3 normal, double depth)
    {
        _stops[_stopCount++] = new(arm, normal, depth);
    }

    // Apply the gyroscopic term in body space, then resolve the remaining
    // normal speed at full suspension travel in wheel order.
    public Basis Integrate(Basis basis, Vector3 velocity, Vector3 local, Vector3 inertia,
        Vector3 moment, Vector3 force, double buried, bool grounded, double pivot, double front)
    {
        var acceleration = (basis.Transposed() * moment - local.Cross(inertia * local)) / inertia;
        Spin = basis * (local + acceleration * (float)_dt).LimitLength(7);
        Velocity = velocity + force * (float)(_dt / _mass);
        for (int iteration = 0; iteration < 4; iteration++)
            for (int i = 0; i < _stopCount; i++)
            {
                var hit = _stops[i];
                double target = Min(.37, hit.Depth * .09 / _dt);
                double closing = target - (Velocity + Spin.Cross(hit.Arm)).Dot(hit.Normal);
                if (closing <= 0) continue;
                var axis = hit.Arm.Cross(hit.Normal);
                var angular = basis * ((basis.Transposed() * axis) / inertia);
                double push = closing / (1 / _mass + axis.Dot(angular));
                Velocity += hit.Normal * (float)(push / _mass);
                Spin += angular * (float)push;
            }
        if (Spin.LengthSquared() > .000001)
            basis = (new Basis(Spin.Normalized(), (float)(Spin.Length() * _dt)) * basis).Orthonormalized();
        if (buried > 0 && grounded)
        {
            var planar = new Vector2(Velocity.X, Velocity.Z).MoveToward(Vector2.Zero, (float)(_dt * 9.81 * .69 * buried));
            Velocity = new Vector3(planar.X, Velocity.Y, planar.Y);
        }
        if (_digging)
        {
            var arm = basis.Z * (float)front;
            double lever = Smooth(.01, .12, Abs(pivot)) * Spin.Y;
            Velocity = new Vector3((float)(-arm.Z * lever), Velocity.Y, (float)(arm.X * lever));
        }
        return basis;
    }

    public Vector3 AirMoment(Basis basis, Vector3 velocity, Vector3 inertia, Vector3 local, double turn,
        double roll, double bar, double lean, bool assist, double control)
    {
        if (turn * Carve < .15 || _drift > .15 || !assist) Carve = 0;
        double yaw = Carve != 0 ? 0 : turn;
        AirHold = new Vector2(
            Abs(yaw) > .6 && yaw * bar < 0 ? (float)(AirHold.X + _dt) : 0,
            Abs(roll) > .6 && roll * lean > 0 ? (float)(AirHold.Y + _dt) : 0);
        double speed = Mix(.62, 1, Smooth(.42, .92, control));
        double yawRate = Mix(2.05, 3.94, Smooth(.29, .81, AirHold.X));
        double rollRate = Mix(1.72, 4.41, Smooth(.48, .88, AirHold.Y));
        var rates = new Vector3((float)(_pitch * 4.08), (float)(-yaw * yawRate), (float)(lean * rollRate)) * (float)speed;
        var gain = new Vector3(5.8f, 7.7f, 7.1f) * (float)Sqrt(control);
        // Pure yaw is world vertical. Mixed commands are body-relative.
        double tilt = Max(Abs(_pitch), Abs(lean));
        double pure = (1 - Smooth(.05, .35, tilt)) * Smooth(.3, .8, basis.Y.Y);
        rates += (basis.Transposed() * Vector3.Up - Vector3.Up) * rates.Y * (float)pure;
        double spinning = pure * Smooth(.10, .72, Abs(yaw)) * (1 - _drift);
        gain.Z = (float)Mix(gain.Z, gain.Y, spinning);
        var accel = (rates - local) * gain;
        if (assist)
        {
            double release = 1 - Smooth(.02, .28, Max(tilt, Abs(yaw)));
            double settle = Smooth(.12, .64, basis.Y.Y) * release;
            var path = new Vector3(velocity.X, 0, velocity.Z).Normalized();
            double align = basis.Z.Cross(path).Y;
            double forward = Smooth(.03, .65, basis.Z.Dot(path));
            double grade = Clamp(Atan2(velocity.Y, Max(8, Abs(velocity.Dot(basis.Z)))) * .55, -.26, .29);
            double pitch = Clamp(Asin(Clamp(basis.Z.Y, -1, 1)) - grade, -.58, .58);
            double bank = Clamp(Atan2(basis.X.Y, basis.Y.Y) * 3.65, -1.87, 1.87);
            var neutral = new Vector3(
                (float)((pitch * 13 - local.X * 6.62) * control),
                (float)((align * 11.7 * forward - local.Y * 4.68) * control),
                (float)((-bank - local.Z) * 6.5 * Max(.76, control)));
            if (Carve != 0)
                neutral.Y += (float)(bar * Mix(4.36, 2.28, Smooth(12, 32, velocity.Length())) * control);
            accel = accel.Lerp(neutral, (float)settle);
            double whip = _drift * pure * Smooth(.01, .35, Abs(yaw));
            accel.Y = (float)Mix(accel.Y, (-yaw * 2.72 + align * 3.45 - local.Y) * gain.Y, whip);
        }
        return basis * (inertia * accel + local.Cross(inertia * local) * (float)spinning);
    }

    // Capture both bodies before applying a collision. A hard release
    // uses the pre-impact velocity and spin for the ejected rider.
    private readonly record struct Body(Basis Basis, Vector3 Inertia, double Mass, double Reach, double Radius)
    {
        public Vector3 Angular(Vector3 moment) => Basis * ((Basis.Transposed() * moment) / Inertia);
    }

    private Body _body;
    public Vector3 Position { get; set; }
    public double Closing { get; private set; }

    public void Capture(Transform3D pose, Vector3 velocity, Vector3 spin, Vector3 inertia,
        double mass, double reach, double radius)
    {
        Position = pose.Origin;
        Velocity = velocity;
        Spin = spin;
        _body = new(pose.Basis, inertia, mass, reach, radius);
    }

    // Fixed obstacle against the chassis. An off-centre blow can rotate
    // the vehicle away. Dissipate sliding along the surface without reversing
    // it and use the same release criterion as a chassis-to-chassis hit.
    internal void Strike(Vector3 normal, float lever)
    {
        var incoming = Velocity;
        var rotation = Spin;
        var arm = Orientation.Z * lever - normal * (float)BodyRadius;
        double closing = -(Velocity + Spin.Cross(arm)).Dot(normal);
        if (closing <= 0) return;
        CaptureBody();
        double Apply(Vector3 direction, double speed, double limit)
        {
            var moment = arm.Cross(direction);
            var angular = _body.Angular(moment);
            double magnitude = Min(limit, speed / (1 / Mass + moment.Dot(angular)));
            Velocity += direction * (float)(magnitude / Mass);
            Spin += angular * (float)magnitude;
            return magnitude;
        }
        double impulse = Apply(normal, closing * 1.09, double.PositiveInfinity);
        var slip = (Velocity + Spin.Cross(arm)).Slide(normal);
        float speed = slip.Length();
        if (speed > .001f) Apply(-slip / speed, speed, .26 * impulse);
        ImpactFrom(impulse, closing, incoming, rotation);
    }

    // Closest points of the two chassis capsules, followed by one equal
    // and opposite impulse. A negative result indicates no overlap.
    public double Collide(VehicleDynamics other)
    {
        var a = _body.Basis.Z;
        var b = other._body.Basis.Z;
        var delta = other.Position - Position;
        double c = a.Dot(b), lengthA = a.Dot(delta), lengthB = b.Dot(delta);
        double u = Abs(c) < .9999 ? (lengthA - c * lengthB) / (1 - c * c) : lengthA * .5;
        u = Clamp(u, -_body.Reach, _body.Reach);
        double w = Clamp(u * c - lengthB, -other._body.Reach, other._body.Reach);
        u = Clamp(lengthA + w * c, -_body.Reach, _body.Reach);
        var between = delta + b * (float)w - a * (float)u;
        double gap = between.Length();
        double penetration = _body.Radius + other._body.Radius - gap;
        if (penetration <= 0) return -1;
        var n = gap > .0001 ? between / (float)gap : Vector3.Right;
        double proportion = other._body.Mass / (_body.Mass + other._body.Mass);
        Position -= n * (float)penetration * (float)proportion;
        other.Position += n * (float)penetration * (float)(1 - proportion);
        var armA = a * (float)u + n * (float)_body.Radius;
        var armB = b * (float)w - n * (float)other._body.Radius;
        Closing = (Velocity + Spin.Cross(armA) - other.Velocity - other.Spin.Cross(armB)).Dot(n);
        if (Closing <= 0) return 0;
        var momentA = armA.Cross(n);
        var momentB = armB.Cross(n);
        var angularA = _body.Angular(momentA);
        var angularB = other._body.Angular(momentB);
        double inverseMass = 1 / _body.Mass + 1 / other._body.Mass + momentA.Dot(angularA) + momentB.Dot(angularB);
        double impulse = 1.14 * Closing / inverseMass;
        Velocity -= n * (float)(impulse / _body.Mass);
        other.Velocity += n * (float)(impulse / other._body.Mass);
        Spin -= angularA * (float)impulse;
        other.Spin += angularB * (float)impulse;
        return impulse;
    }
}
