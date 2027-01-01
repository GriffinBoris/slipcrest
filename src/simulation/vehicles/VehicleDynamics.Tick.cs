using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    public Basis Orientation { get; set; } = Basis.Identity;
    public bool Grounded { get; set; } = true;
    public bool Parked { get; set; }
    public Vector3 Rest { get; set; }
    public bool Predicting { get; set; }
    public bool Flying { get; set; }
    public bool AirAssist { get; set; } = true;
    public bool Manual { get; set; }
    public bool ClutchPressed { get; set; }
    public bool Bogged { get; set; }
    public double BogLevel { get; set; }
    public double TowLoad { get; set; }
    public double SurfacePulse { get; set; }
    public double Work { get; set; }
    public double RutGauge { get; set; }
    public double Touchdown { get; set; }
    public double Impact { get; set; }
    public double LandingTime { get; set; }
    public double RideTime { get; set; }
    public double Total { get; set; }
    public double MaxSpeed { get; set; }
    public double Air { get; set; }
    public double Peak { get; set; }
    public double LastAir { get; set; }
    public double LastDistance { get; set; }
    public double LastPeak { get; set; }
    public double BestAir { get; set; }
    public Vector3 JumpOrigin { get; set; }
    public int LaunchCount { get; set; }
    public string Stunt { get; set; } = "";
    private Transform3D Pose => new(Orientation, Position);

    public bool Shift(int direction)
    {
        if (!Manual || Disabled > 0 || ShiftDelay > 0 || direction is not (1 or -1)) return false;
        int selected = Gear + direction;
        if (selected < 1 || selected >= _ratios.Length) return false;
        double axle = Max(Abs(AxleRate), Abs(Velocity.Dot(Orientation.Z)) / _wheels[^1].radius);
        if (direction < 0 && axle * _ratios[selected] * Gearing * RpmPerRad > 10250) return false;
        Gear = selected;
        ShiftDelay = direction > 0 ? .145 : .115;
        return true;
    }

    public double DriveAxle(double dt, double speed, bool reverse, double corner)
    {
        BeginTick(dt, Throttle, speed, Mass, FrontHold, PitchInput, ClimbLoad, Spinup, Drift, Wear);
        var rear = _wheels[^1];
        return Drive(AxleRate, rear.radius, Gearing, Pull, Watts, Grounded, Manual, ClutchPressed, reverse, Brake,
            Orientation.Z.Y, rear.loose, Induction, Turbo, corner, Temperature, Cutout > 0, Damage, Limp);
    }

    public double DriftAngle()
    {
        if (!Grounded || Abs(SlipAngle) < .14) return 0;
        if (SlideControl < .35 && (PowerOversteer < .35 || Abs(Velocity.Dot(Orientation.X)) < 1.4)) return 0;
        return _wheels[^1].force > 5 || (_quad && _wheels[2].force > 5) ? Abs(SlipAngle) : 0;
    }

    // Network replay must not advance the display filter.
    public void SampleRut(double dt) => RutGauge = Mix(RutGauge, RutDepth, 1 - Exp(-dt * 8));

    // Both local rides and network resimulation enter here. Contacts,
    // suspension, traction and body integration share the same fixed step.
    public void Tick(SandSimulation sand, double dt, double gas, double stop, double turn, double pitch,
        double roll, bool slide)
    {
        // A predicted tick runs again after each correction.
        if (!Predicting) Grime(dt);
        if (Wear) UpdateWear(dt);
        // Without a rider the machine obeys the same forces, with nobody on
        // the controls and nobody to balance it.
        bool thrown = Disabled > 0;
        if (thrown)
        {
            gas = turn = pitch = roll = 0;
            // The engine stalls and drags the wheels to a stop.
            stop = .35;
            slide = false;
            ClutchPressed = true;
        }

        ShiftDelay = Max(0, ShiftDelay - dt);
        if (Parked)
        {
            if (gas + stop < .02 && Position.IsEqualApprox(Rest) && Orientation.Y.Y > .65 && Velocity.IsZeroApprox()
                && !sand.Shifting(Position.X, Position.Z)) return;
            Parked = false;
        }
        if (!thrown) RideTime += dt;
        double speed = Velocity.Dot(Orientation.Z);
        Impact = Max(0, Impact - dt * 2.55);
        LandingTime = Max(0, LandingTime - dt);
        Chassis(Tread, Paddle, Mass * Gravity / _wheels.Length);
        if (!_classic) Ride(sand, dt, gas, stop, turn, pitch, roll, slide);
        else
        {
            Controls(sand, Pose, Velocity, Spin, dt, gas, stop, turn, pitch, roll, slide, Grounded, ClutchPressed, Manual,
                TowLoad, ThrottleRate, Mass, Tread);
            double drive = DriveAxle(dt, speed, Reverse, CornerLoad);
            StepWheels(sand, Position, Orientation, Velocity, Spin, drive, Steer, Coupling, Footprint, Brake, AirDrag, ClutchPressed, Dust);
        }
        double blow = Ground(sand);
        // Water that carries the machine is ground to ride on, not a jump.
        bool riding = Contacts > 0 || Buoyed > .2;
        Grounded = riding || Scraping;
        if (Contacts == 0)
        {
            Surface = Vector3.Up;
            LandingSpeed = Max(0, -.6 * Velocity.Y);
        }
        if (!Predicting) SampleRut(dt);
        Work = Mix(Work, SandWork, 1 - Exp(-dt * 17));
        SurfacePulse = Grounded ? Max(Min(Pulse, 1), SurfacePulse - dt * 4) : 0;
        Stunt = "";
        Touchdown = Max(0, Touchdown - dt);
        var local = Orientation.Transposed() * Spin;
        if (thrown) Flying = false;
        else if (riding)
        {
            // A predicted crash waits for the host, and until then the machine moves on.
            if (Flying && Air > .32 && !Land() && Disabled > 0) return;
            Flying = false;
            Air = Peak = 0;
            if (_classic) Stunt = Balance(sand, Pose, Velocity, Spin, local, Inertia, Caged);
        }
        else if (!Scraping)
        {
            SideLoad = 0;
            RearBalance = false;
            if (!Flying)
            {
                JumpOrigin = Position;
                LaunchDirection = new Vector3(Velocity.X, 0, Velocity.Z).Normalized();
                if (LaunchDirection.IsZeroApprox())
                    LaunchDirection = new Vector3(Orientation.Z.X, 0, Orientation.Z.Z).Normalized();
            }
            if (_classic) Flight(local, turn, roll);
            Flying = true;
            Air += dt;
            Peak = Max(Peak, Position.Y - sand.Height(Position.X, Position.Z, Position.Y) - Com);
        }
        if (!_classic && !thrown) Steady(local);
        Force += _push;
        Moment += _twist;
        AdvanceBody(sand, local, blow);
        if (!thrown) return;
        if (!Caged || Disabled > dt || Velocity.Length() < 2) Disabled -= dt;
        if (Disabled <= 0 || (_rise && CanRise)) RecoverAt(sand, CrashYaw);
    }

    // Compare the chassis with the local landing face. Yaw alone is safe. A
    // cage takes whatever comes and lets the machine roll.
    private bool Land()
    {
        var up = Surface.Normalized();
        double tilt = Orientation.Y.Dot(up);
        bool nose = !_quad && Fronts == Contacts && Orientation.Z.Dot(up) < -.62;
        if (!Caged && ((LandingSpeed > 5 && tilt < .56) || (nose && LandingSpeed > 8.5)))
        {
            Crash(Velocity, Spin);
            return false;
        }
        Touchdown = .24;
        LastAir = Air;
        LastDistance = new Vector2(Position.X - JumpOrigin.X, Position.Z - JumpOrigin.Z).Length();
        BestAir = Max(BestAir, Air);
        LastPeak = Peak;
        LandingTime = 2.25;
        ++LaunchCount;
        Impact = Clamp(LandingSpeed / 11, .12, 1);
        if (Wear) Damage = Min(1, Damage + .18 * Smooth(8, 16, LandingSpeed));
        return true;
    }

    // No belts save a machine from a harder blow than this on cage or wheels,
    // about a fall of seven metres.
    private const double Violent = 12;
    // Nor can bars be held against a wave that tears harder than this.
    private const double Clinging = 5;

    private void AdvanceBody(SandSimulation sand, Vector3 local, double blow)
    {
        // Keep the pre-impact momentum for ejection.
        var incoming = Velocity;
        var rotation = Spin;
        Orientation = Integrate(Orientation, Velocity, local, Inertia, Moment, Force);
        ReadHole();
        Position += Velocity * (float)_dt;
        if (Disabled > 0) return;
        Total += _dt * Velocity.Length();
        MaxSpeed = Max(MaxSpeed, Velocity.Length() * 3.6);
        double ground = sand.Height(Position.X, Position.Z, Position.Y);
        double clearance = Position.Y - ground;
        bool tipped = SideLoad > .24 && Orientation.Y.Dot(Surface.Normalized()) < .44;
        bool over = (clearance < 1.1 || _draft > Com - 1.1) && (Orientation.Y.Y < .12 || tipped);
        if (blow > Violent || (!Caged && (over || Tug > Clinging))) Crash(incoming, rotation);
        // A cage rolls on until it lies still, on its side or on its roof.
        bool still = Caged && Orientation.Y.Dot(sand.Support(Position.X, Position.Z, Position.Y)) < .5
            && Velocity.Length() < .6 && Spin.Length() < .5;
        _stranded = still ? _stranded + _dt : 0;
        if (_stranded > .8) Strand(incoming, rotation);
        if (Stunt.Length > 0 && !Supported(sand, Pose, Stunt == "Wheelie")) Stunt = "";
    }
}
