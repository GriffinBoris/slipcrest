using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

/// <summary>One powertrain per vehicle. Replay and live inputs advance the same state.</summary>
public partial class VehicleDynamics : RefCounted
{
    internal const double RpmPerRad = 60 / Tau;
    private const double Idle = 1400 / RpmPerRad;
    private double[] _ratios = [];
    private int _kind;
    private bool _quad;
    public double TorquePeak { get; set; }
    public double EngineInertia { get; set; }
    public double WheelInertia { get; set; }
    public double LaunchSlip { get; set; }
    private double _dt, _throttle, _speed, _mass, _frontHold, _pitch, _climb, _spinup, _drift;
    private bool _wear;

    public double Omega { get; set; } = Idle;
    public double Boost { get; set; }
    public double Heat { get; set; }
    public double Clutch { get; set; }
    public double Shaft { get; set; }
    public double Rpm { get; set; } = 1400;
    public int Gear { get; set; } = 1;
    public double ShiftDelay { get; set; }

    private double Crank(double omega, double watts)
    {
        double band = Clamp(omega / TorquePeak, 0, 1);
        return watts * (.79 + .21 * band * (2 - band)) / Max(omega, TorquePeak);
    }

    private static double Delivery(double pressure, int induction, bool turbo) => induction switch
    {
        2 => .925 + .075 * pressure,
        1 => .727 + .273 * pressure,
        _ => turbo ? .745 + .255 * pressure : 1
    };

    public Vector2 Dyno(double revs, double watts, int induction, bool turbo)
    {
        double omega = revs / RpmPerRad;
        double pressure = induction == 2 ? Smooth(800, 3000, revs) : Smooth(1800, 5100, revs);
        double torque = Crank(omega, watts) * Delivery(pressure, induction, turbo) * (1 - Smooth(9330, 10250, revs));
        return new Vector2((float)(torque * omega / 745.7), (float)(torque * .737562));
    }

    public void BeginTick(double dt, double throttle, double speed, double mass, double frontHold,
        double pitch, double climb, double spinup, double drift, bool wear)
    {
        _dt = dt;
        _throttle = throttle;
        _speed = speed;
        _mass = mass;
        _frontHold = frontHold;
        _pitch = pitch;
        _climb = climb;
        _spinup = spinup;
        _drift = drift;
        _wear = wear;
    }

    public double Drive(double axle, double radius, double gearing, double pull, double watts,
        bool grounded, bool manual, bool disengaged, bool reverse, double brake, double gradeY,
        double loose, int induction, bool turbo, double corner, double temperature,
        bool cutout, double damage, bool limp)
    {
        // Spun in a hole, the converter lets the automatic reach into its next gear.
        double reach = manual ? 0 : .25 * Dug * Smooth(.5, 1, _throttle);
        double ratio = _ratios[Gear] * gearing * (Gear > 2 ? 1 : 1 - reach);
        double slip = axle * radius - _speed;
        double axleRpm = Abs(axle * ratio) * RpmPerRad;
        if (!manual && !disengaged && ShiftDelay <= 0 && grounded)
        {
            // Three long pulls instead of six short ones. The engine is strong enough to start in second.
            Gear += Gear & 1;
            // Spinning wheels alone do not ask for the next one. It never drops back
            // at a speed where it would go up, or it would hunt between the two.
            if (axleRpm > 9050 && Gear < 6 && _speed / radius * _ratios[Gear + 2] * gearing * RpmPerRad > 2100)
            {
                Gear += 2;
                ShiftDelay = .155;
            }
            else if (axleRpm < 2000 && Gear > 2)
            {
                Gear -= 2;
                ShiftDelay = .145;
            }
            ratio = _ratios[Gear] * gearing * (Gear > 2 ? 1 : 1 - reach);
        }
        double demand = Abs(_throttle);
        bool overrun = manual && _throttle <= .01 && _speed > 1 && axleRpm > 2480;
        double launch = overrun ? Smooth(2480, 3900, axleRpm) : Smooth(0, .22, demand);
        double shiftLoad = 1 - .36 * Smooth(.075, .125, ShiftDelay);
        Clutch = disengaged ? 0 : Mathf.MoveToward(Clutch, launch * shiftLoad, _dt * 15);
        double reverseLimit = reverse ? Clamp(.76 + _speed * .105, 0, .72) : 1;
        double direction = overrun ? 1 : Sign(_throttle);
        double coupled = axle * direction * ratio;
        // The converter of the automatic slips at low revs and locks up as they rise.
        // It works like a shorter gear for torque and drag, without a shift to hear.
        double converter = manual ? 1 : 1.45 - .45 * Smooth(5200, 7200, Rpm);
        double capacity = Crank(Omega * converter, watts) * converter;
        double limit = _mass * pull * radius / ratio;

        if (grounded && _drift < .05 && brake < .1 && !disengaged)
        {
            double reserve = Smooth(.67, .99, _throttle);
            capacity *= 1 + .14 * reserve + .32 * _climb;
            limit *= 1 + .04 * reserve + .18 * _climb;
        }
        if (!_quad)
        {
            double grade = Smooth(.19, .42, gradeY) * Smooth(6, 20, _speed);
            double load = 1 - .26 * (1 - Smooth(.15, .61, loose)) * grade;
            capacity *= load;
            limit *= load;
        }
        if (turbo || induction != 0)
        {
            double target = demand * Smooth(1800, 5100, Rpm) * (.18 + .82 * Clutch);
            double response = target > Boost ? 5.7 : demand < .18 ? 9.1 : 3.4;
            if (induction == 2)
            {
                target = demand * Smooth(800, 3000, Rpm);
                response = 28;
            }
            Boost = Mix(Boost, target, 1 - Exp(-_dt * response));
            double output = Delivery(Boost, induction, turbo);
            capacity *= output;
            limit *= output;
        }
        if (_wear)
        {
            double load = Smooth(85, 540, Abs(Omega - coupled)) * Clutch * demand;
            Heat = Clamp(Heat + _dt * (.087 * load - .049 - .03 * Smooth(6, 26, Abs(_speed))), 0, 1);
            double reduce = cutout ? 0 : 1 - .36 * Smooth(113, 142, temperature) - damage * .38;
            reduce *= 1 - .42 * Smooth(.65, 1, Heat);
            if (limp) reduce = Min(.36, reduce);
            capacity *= reduce;
            limit *= reduce;
        }
        double rpmTarget = disengaged ? Idle + demand * 925 : Max(coupled + 155 * demand, Idle + demand * 320);
        double requested = demand * limit * reverseLimit * 1.04;
        if (_throttle > .05 && grounded && _drift < .05 && _pitch > -.28)
        {
            double target = (LaunchSlip + .059 * Max(0, _speed)) * (.54 + .46 * Smooth(.13, .64, loose));
            // Water gives way under the tread, so there a rider holds it wide open.
            target += Max(8 * _spinup, 1.3 * _climb) + 14 * _frontHold + 7.6 * corner + 10 * Min(1, Buoyed);
            target -= .36 * _climb * (1 - _spinup) * Smooth(20, 30, _speed);
            requested *= 1 - Clamp(1 - 4.25 / pull, .63, .89) * Smooth(target, target + 3.9, slip);
        }
        // Resolve the clutch as a bounded impulse between crank and axle.
        double trim = (rpmTarget - Omega) * EngineInertia * 14;
        double burn = Clamp(requested + trim, 0, capacity * demand) * (1 - Smooth(9330, 10250, Rpm));
        double friction = (Omega - Idle) * EngineInertia * (.35 + 3.85 * (1 - demand)) * converter * converter;
        Omega += (burn - friction) * _dt / EngineInertia;
        double axleInertia = WheelInertia * (_quad ? 2 : 1);
        double inverse = 1 / EngineInertia + ratio * ratio / axleInertia;
        double drag = overrun ? -.109 * limit : 0;
        double impulse = Clamp((Omega - coupled) / inverse, drag * _dt * Clutch, requested * _dt * Clutch);
        Omega = Clamp(Omega - impulse / EngineInertia, Idle, 1080);
        Rpm = Omega * RpmPerRad;
        Shaft = direction * impulse * ratio / _dt;
        return Shaft / radius;
    }
}
