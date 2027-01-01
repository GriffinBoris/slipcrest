using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    public double Damage { get; set; }
    public double Temperature { get; set; } = 75;
    public double Cutout { get; set; }
    public bool Limp { get; set; }
    public int CrashCount { get; set; }
    public Vector3 CrashVelocity { get; set; }
    public Vector3 CrashSpin { get; set; }
    public double CrashYaw { get; set; }
    // Seconds left on the ground before somebody who does nothing gets up.
    public double Disabled { get; set; }
    public const double LieTime = 15;
    // Long enough to see the throw out.
    public const double ThrowTime = 1.2;
    private bool _rise;
    // The driver asks to get up. Asked too early, it happens as soon as it can.
    public void GetUp() => _rise = Disabled > 0;
    // Whoever sits in a cage only waits until it has stopped rolling.
    public bool CanRise => Disabled > 0 && (Disabled <= LieTime - ThrowTime || (Caged && Velocity.Length() < 2));
    // How long a caged machine has lain still the wrong way up.
    private double _stranded;

    private void UpdateWear(double dt)
    {
        Limp |= Damage >= .78;
        foreach (var w in _wheels) w.failure |= w.bend >= .78;
        double heat = Disabled > 0 ? 0 : Abs(Throttle) * (1.2 + 4.2 * Smooth(3400, 9000, Rpm) + 1.7 * Boost);
        double cooling = (.027 + .0025 * Min(45, Velocity.Length())) * (Temperature - 61);
        Temperature = Clamp(Temperature + dt * (heat - cooling), 61, 149);
        if (Temperature >= 146) Cutout = 4;
        if (Cutout <= 0) return;
        Temperature = Max(80, Temperature - 7.6 * dt);
        Cutout = Max(0, Cutout - dt);
    }

    public void Service()
    {
        Heat = Cutout = Damage = 0;
        Temperature = 75;
        Limp = false;
        foreach (var w in _wheels)
        {
            w.bend = w.tread_loss = 0;
            w.failure = false;
        }
    }

    private void ReleaseControls()
    {
        Parked = Bogged = ClutchPressed = Digging = Flying = false;
        Stunt = "";
        SlideControl = Powerslide = SlipAngle = Dug = Drift = FrontHold = BogLevel = 0;
        Boost = Clutch = Shaft = Work = SurfacePulse = Air = Throttle = Brake = 0;
        foreach (var w in _wheels)
        {
            w.contact = false;
            w.roost = default;
            w.stand = default;
            w.slip = w.shear = w.sink = w.plow = w.caught = w.strike = w.force = 0;
        }
    }

    public void Spawn(SandSimulation sand, Vector2 at, double yaw, double y = double.PositiveInfinity)
    {
        var normal = sand.Normal(at.X, at.Y, y: y);
        var left = normal.Cross(new Basis(Vector3.Up, (float)yaw).Z).Normalized();
        Orientation = new(left, normal, left.Cross(normal));
        Position = new Vector3(at.X, (float)sand.Height(at.X, at.Y, y), at.Y) + normal * (float)Com;
        // A centre sample on a brink can leave all wheels hanging.
        double top = double.NegativeInfinity, bottom = double.PositiveInfinity;
        foreach (var w in _wheels)
        {
            var foot = Position + Orientation * (w.anchor - Vector3.Up * (float)w.radius);
            double rise = sand.Height(foot.X, foot.Z, y) - foot.Y;
            top = Max(top, rise);
            bottom = Min(bottom, rise);
        }
        if (top < -.68 * Sag && bottom < -Sag)
        {
            double correction = Max(top - (Travel - Sag) * .78, Max((top + bottom) * .5, -Com * .39));
            Position = new(Position.X, (float)(Position.Y + correction), Position.Z);
        }

        ReleaseControls();
        Velocity = Spin = Scrub = CrashVelocity = CrashSpin = default;
        Grounded = Parked = true;
        Rest = BodyContact = Position;
        RutDepth = RutGauge = Peak = Impact = Disabled = Touchdown = SideLoad = Tug = _stranded = 0;
        BarInput = LandingTime = ShiftDelay = Tuck = LeanInput = PitchInput = 0;
        _rise = false;
        Omega = Idle;
        Rpm = 1400;
        Gear = 1;
        foreach (var w in _wheels)
        {
            w.compression = w.hop = w.speed = w.loose = w.moisture = w.lateral_slip = w.sidewall = w.steer = 0;
        }
    }

    // Nobody gets up inside a boulder. They roll the machine a step or two aside.
    private void RecoverAt(SandSimulation sand, double yaw)
    {
        var (at, y) = (new Vector2(Position.X, Position.Z), Position.Y);
        for (int i = 0; i < 90; i++)
        {
            Spawn(sand, at + Vector2.FromAngle(2.4f * i) * (.45f * (float)Sqrt(i)), yaw, y);
            if (!Blocked(sand)) return;
        }
        Spawn(sand, at, yaw, y);
    }
    public void Recover(SandSimulation sand) => RecoverAt(sand, Disabled > 0 ? CrashYaw : Atan2(Orientation.Z.X, Orientation.Z.Z));

    public void Bury(SandSimulation sand)
    {
        if (Bogged) return;
        var rear = _wheels[^1];
        var center = Position + Orientation * new Vector3(0, rear.anchor.Y, rear.anchor.Z);
        var line = new Vector2(Orientation.Z.X, Orientation.Z.Z).Normalized();
        double depth = Min(.44, rear.radius * 1.28);
        sand.RescuePit(new(center.X, center.Z), line, Abs(rear.anchor.X), depth);
        Orientation *= new Basis(Vector3.Right, (float)-Asin(depth / Wheelbase));
        Position = new(Position.X, (float)(Position.Y - depth * _wheels[0].anchor.Z / Wheelbase), Position.Z);
        Rest = Position;
        RutDepth = depth;
        BogLevel = 1;
        Bogged = true;
        Parked = false;
    }

    public void Crash(Vector3 incoming, Vector3 rotation)
    {
        if (Predicting || Disabled > 0) return;
        if (Wear) Damage = Min(1, Damage + .24);
        Impact = 1;
        Strand(incoming, rotation);
    }

    // Nothing the driver does moves the machine any more, so offer to get up.
    private void Strand(Vector3 incoming, Vector3 rotation)
    {
        if (Predicting || Disabled > 0) return;
        ++CrashCount;
        CrashVelocity = incoming;
        CrashSpin = rotation;
        bool backwards = new Vector2(incoming.X, incoming.Z).Length() > 3 && incoming.Dot(Orientation.Z) < 0;
        CrashYaw = backwards ? Atan2(incoming.X, incoming.Z) : Atan2(Orientation.Z.X, Orientation.Z.Z);
        Disabled = LieTime;
        ReleaseControls();
    }

    public void Breach(Vector3 direction)
    {
        if (Disabled > 0 || Predicting) return;
        var push = direction.Slide(Vector3.Up).Normalized();
        Velocity = Velocity * .45f + push * 8.5f + Vector3.Up * 9;
        Spin = push.Cross(Vector3.Up) * (Caged ? 3 : 5);
        Crash(Velocity, Spin);
    }

    private void CaptureBody() => Capture(Pose, Velocity, Spin, Build, Mass, BodyReach, BodyRadius);

    private void ImpactFrom(double impulse, double closing, Vector3 incoming, Vector3 rotation)
    {
        if (closing > 2) Impact = Max(Impact, Min(1, closing * .085));
        if (impulse > Mass * 11) Crash(incoming, rotation);
    }

    public void Resolve(VehicleDynamics other)
    {
        if (Disabled > 0 || other.Disabled > 0) return;
        double reach = BodyReach + other.BodyReach + BodyRadius + other.BodyRadius;
        if (Middle.DistanceSquaredTo(other.Middle) > reach * reach) return;
        var a = Velocity;
        var b = other.Velocity;
        var wa = Spin;
        var wb = other.Spin;
        CaptureBody();
        other.CaptureBody();
        double impulse = Collide(other);
        if (impulse < 0) return;
        ImpactFrom(impulse, Closing, a, wa);
        other.ImpactFrom(impulse, Closing, b, wb);
    }
}
