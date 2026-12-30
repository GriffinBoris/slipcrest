using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    private static readonly double[] RackLimit = [.59, .53, .57, .555, .526, .493];
    public bool Digging { get => _digging; set => _digging = value; }
    public double Throttle { get => _throttle; set => _throttle = value; }
    public double PitchInput { get => _pitch; set => _pitch = value; }
    public double Drift { get => _drift; set => _drift = value; }
    public double FrontHold { get => _frontHold; set => _frontHold = value; }
    public double ClimbLoad { get => _climb; set => _climb = value; }
    public double Spinup { get => _spinup; set => _spinup = value; }
    public double Brake { get; set; }
    public double SettledDemand { get; set; }
    public double Breakout { get; set; }
    public bool ClutchHeld { get; set; }
    public double Kick { get; set; }
    public double BarInput { get; set; }
    public double Steer { get; set; }
    public double LeanInput { get; set; }
    public double Tuck { get; set; }
    public double SlipAngle { get; set; }
    public double SlideControl { get; set; }
    public double Powerslide { get; set; }
    public double PowerOversteer { get; set; }
    public double SideLoad { get; set; }
    public double Stoppie { get; set; }
    public bool RearBalance { get; set; }
    public double Pivot { get; set; }
    public double CornerLoad { get; private set; }
    public bool Reverse { get; private set; }
    public double Buried => _turn.Buried;
    private double _swing, _follow, _flow;
    private double Sliding => Max(SlideControl, PowerOversteer);
    public double AxleRate => _quad ? (_wheels[^1].speed + _wheels[^2].speed) * .5 : _wheels[^1].speed;

    public void Controls(SandSimulation sand, Transform3D pose, Vector3 v, Vector3 spin, double dt, double gas,
        double stop, double turn, double pitch, double roll, bool lever, bool grounded, bool clutch, bool manual,
        double tow, double bog, double throttleRate, double mass, int tire)
    {
        var basis = pose.Basis;
        double speed = v.Dot(basis.Z), magnitude = Abs(speed);
        Digging = grounded && !clutch && !lever && gas > .25 && stop > .45 &&
            magnitude < (Digging ? 2.3 : 1.25) && tow < .05;
        double relief = Smooth(.035, .52, tow);
        double buried = Smooth(.68, .96, bog) * (1 - relief);
        Breakout = Digging ? 1.85 : Max(0, Breakout - dt);
        Reverse = grounded && !clutch && stop > .1 && speed < .49 && gas < .1;
        double trigger = !Reverse && gas > Throttle ? throttleRate : 6;
        Throttle = Mathf.MoveToward(Throttle, Reverse ? -stop : gas, dt * trigger);
        Brake = Mathf.MoveToward(Brake, Reverse ? 0 : stop, dt * 9);
        double demand = clutch ? 0 : Max(Throttle, 0);
        if (ClutchHeld && !clutch && manual && grounded) Kick = Smooth(4800, 8700, Rpm) * demand;
        ClutchHeld = clutch;
        Kick = Max(0, Kick - dt * 3.9);
        Spinup = ClimbLoad = 0;
        if (grounded && !Digging && !lever && Drift < .05 && Brake < .1 && demand > .42)
        {
            Spinup = Smooth(.19, .50, demand - SettledDemand) * Smooth(.32, .83, demand);
            var run = new Vector2(basis.Z.X, basis.Z.Z).Normalized();
            double x = pose.Origin.X, z = pose.Origin.Z;
            double rise = sand.Base(x + run.X, z + run.Y) - sand.Base(x - run.X, z - run.Y);
            ClimbLoad = Smooth(.05, .33, rise * .5) * Smooth(.42, .98, demand);
        }
        double walking = .72 * ClimbLoad * (1 - Smooth(.5, 8, magnitude));
        var rear = _wheels[^1];
        double yielding = Mix(.25, 1, Smooth(.10, .24, rear.loose));
        Spinup *= (1 - walking) * yielding;
        ClimbLoad *= yielding;
        SettledDemand = Mix(SettledDemand, demand, 1 - Exp(-dt * (demand > SettledDemand ? 2.15 : 9)));
        FrontHold = grounded && !lever && speed >= -1
            ? Smooth(.35, .82, demand) * Smooth(.22, .86, Brake) * (1 - Smooth(10, 17, magnitude)) * (1 - relief) : 0;

        // Steering rack movement is independent of yaw. A tire can scrub
        // across the surface before it has enough purchase to turn the body.
        double groundSpeed = new Vector2(v.X, v.Z).Length();
        double pace = Smooth(15, 32, groundSpeed);
        double rate = (_quad ? 12.7 : 11.2) + Smooth(7, 24, magnitude) * 8;
        if (grounded && !lever && turn * BarInput != 0) rate *= turn * BarInput > 0 ? 1.83 : 1.48;
        if (lever) rate = (_quad ? 7.6 : 6.8) + Smooth(10, 25, magnitude) * 11;
        BarInput = Mix(BarInput, -turn, 1 - Exp(-dt * rate));
        double steering = BarInput * (1 + .38 * (1 - Abs(BarInput)) * (1 - Drift));
        double rack = Smooth(0, .1, Abs(steering)), press = Smooth(.15, 1, Abs(steering));
        var nose = new Vector3(basis.Z.X, 0, basis.Z.Z).Normalized();
        var left = Vector3.Up.Cross(nose);
        SlipAngle = grounded ? Atan2(v.Dot(left), Max(2, v.Dot(nose))) : 0;
        // Everything slides on wet clay, so there a rider lets the tail hang out further.
        double mud = _wheels[0].moisture > .5
            ? sand.Water(pose.Origin.X, pose.Origin.Z, sand.Height(pose.Origin.X, pose.Origin.Z)).Mud : 0;
        Steer = Bars(steering, rack, speed, mud, grounded ? v + spin.Cross(basis.Z * _wheels[0].anchor.Z) : v, nose, left, spin.Y);
        PitchInput = Mathf.MoveToward(PitchInput, pitch, dt * 5);
        LeanInput = Mathf.MoveToward(LeanInput, roll, dt * 6);
        Tuck = Mix(Tuck, Clamp(magnitude / 35 + pitch * .38, 0, 1), dt * 6);
        double brakeRate = grounded && !RearBalance ? (lever ? 14 : 5) : 6;
        Drift = Mathf.MoveToward(Drift, lever ? 1 : 0, dt * brakeRate);
        double end = .58 + (_quad ? .16 * pace * (1 - Smooth(.28, .325, rear.radius)) : 0);
        double engage = Smooth(.05, end, Abs(BarInput)) * Smooth(2.5, 6, speed) * (1 - Smooth(.08, .46, Brake));
        if (Digging || RearBalance) SlideControl = 0;
        else if (!grounded) SlideControl = Mathf.MoveToward(SlideControl, 0, dt * (lever ? 1.7 : 9));
        else SlideControl = Mathf.MoveToward(SlideControl, lever ? engage : 0, dt * (lever ? 10 : 3.7));
        Powerslide = clutch ? 0 : SlideControl * Smooth(.18, .65, Throttle);

        // Use measured axle overspeed. Never prescribe a drift angle.
        CornerLoad = 0;
        if (grounded && !Digging && !RearBalance && demand > .75 && speed >= 0)
        {
            double bed = Smooth(.08, .43, rear.loose);
            CornerLoad = Smooth(.75, 1, demand) * Smooth(.07, .92, Abs(steering));
            CornerLoad *= (.68 + .32 * bed) * (1 - Smooth(.04, .48, Brake));
            CornerLoad *= (1 - Drift) * (1 - SlideControl) * (1 - .83 * pace);
            CornerLoad *= .50 + .50 * Smooth(1, 6, magnitude);
            if (tire == 1) CornerLoad *= .84;
        }
        double rearWeight = rear.force + (_quad ? _wheels[2].force : 0);
        CornerLoad *= Smooth(.02, .23, rearWeight / (mass * 9.81));
        PowerOversteer = CornerLoad * Smooth(.8, 5, AxleRate * rear.radius - speed);
        _turn = new(pace, press, rack, PowerOversteer, Powerslide, walking, buried, Breakout, Kick,
            rearWeight, groundSpeed, lever);
    }

    // The bars ask for a share of the side force the front can give there, so
    // full lock is always the hardest turn the ground allows. Slow riding
    // spends that share sooner, to steer out of a rut at once. Past the drift
    // this machine can hold, the rider unwinds them to where the front tire
    // trails along the path and leaves the rest to the player. Throttle and the
    // rear brake open that drift in loose sand and a shut throttle closes it.
    // At a walk the wheel simply points where it is told.
    private double Bars(double steering, double rack, double speed, double mud, Vector3 front, Vector3 nose, Vector3 left, double yaw)
    {
        double limit = RackLimit[_kind];
        double caster = Atan2(front.Dot(left), Max(2, front.Dot(nose)));
        double flow = Smooth(.10, .48, _wheels[0].loose);
        _flow = Smooth(.10, .48, (_wheels[0].loose + _wheels[^1].loose) * .5);
        _follow = Max(rack, Smooth(.04, .20, Abs(SlipAngle)) * Smooth(1, 6, speed));
        double open = .2 + .8 * Max(Drift, Smooth(.15, 1, Throttle)) + .35 * Drift;
        double angle = Holds[_kind].Angle * Mix(.36 + .12 * Drift, open, flow) * (1 + .08 * mud);
        // A rider feels the tail coming round before it gets there.
        double caught = Smooth(angle, angle + .5, (.27 * yaw - SlipAngle) * Sign(steering));
        _swing = steering * Holds[_kind].Swing * (1 - caught);
        double share = Mix(.9, .74, flow) * Pow(Abs(steering), Mix(.6, 1, Smooth(6, 26, speed)));
        double held = caster * _follow + Sign(steering) * Atan(Spend(share, Curve(flow)) * Knee(flow, false)) * (1 - caught);
        return Clamp(Mix(steering * limit, held, Smooth(1.5, 5, speed)), -limit, limit);
    }
}
