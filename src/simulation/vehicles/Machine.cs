#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using System.Globalization;
using Slipcrest.Simulation.Vehicles;

namespace Slipcrest.Runtime;

public partial class Machine : RefCounted
{
    public static class Motor
    {
        public const int STOCK = 0;
        public const int TORQUE = 1;
        public const int HIGH_REV = 2;
        public const int BIG_BORE = 3;
        public const int RACE_BUILD = 4;
    }
    public static class Power
    {
        public const int STANDARD = 0;
        public const int MELLOW = 1;
        public const int RACE = 2;
        public const int HOLESHOT = 3;
        public const int UNLIMITED = 4;
    }
    // SI units. +Z is the nose, +X the rider's left. p is the sprung centre of mass.
    public const double G = 9.81;
    public const double RPM_PER_RAD = 60.0 / Math.Tau;
    public const double IDLE = 1400.0 / RPM_PER_RAD;
    // Combined gearbox and final drive. 120 Hz simulation uses rad/s internally.
    public static readonly GArray RATIOS = new GArray { 0.0, 29.5, 20.35, 14.42, 10.65, 8.04, 6.27 };
    // Wider spread for the high-output rail, UTV and truck. Shorter low
    // gears carry the extra load of moving sand. Sixth stays unchanged.
    public static readonly GArray WIDE_RATIOS = new GArray { 0.0, 38.0, 26.5, 17.0, 11.8, 8.7, 6.27 };
    public static readonly GArray PART_COUNTS = new GArray { 3, 5, 5, 3, 3 };
    public static readonly GArray RATED_WATTS = new GArray { 67800.0, 99000.0, 222000.0, 111500.0, 246000.0, 566400.0 };
    public static readonly GArray DRAWBAR = new GArray { 12.72, 11.44, 14.51, 13.66, 13.65, 13.05 };
    public const double CRASH_TIME = 3.8;
    public const int MX = 0;
    public const int UTILITY = 1;
    public const int RAIL = 2;
    public const int TWIN = 3;
    public const int UTV = 4;
    public const int TRUCK = 5;
    public static readonly GArray SITES = new GArray
    {
        new Vector2(0, 0),
        new Vector2(1130, 928),
        new Vector2(-828, -1104),
        new Vector2(-1990, 2106),
        new Vector2(-5216, 7240),
        new Vector2(44, 1148)
    };
    public static readonly GArray PLACES = new GArray { "Launch Valley", "The Great Sea", "Razorback", "Crescent Basin", "High Divide", "Star Pass" };
    // Typed scene, save and HUD interface. The simulation owns all mutable
    // physics state, including the wheel objects referenced by this view.
    public VehicleDynamics physics = new VehicleDynamics();
    public Sand sand;
    public int kind;
    public bool quad;
    public int tire;
    public int motor;
    public int power;
    public int suspension;
    public int pressure;
    public double footprint
    {
        get => physics.Footprint;
    }
    public double contact_area
    {
        get => physics.ContactArea;
    }
    public bool bogged
    {
        get => physics.Bogged;
        set => physics.Bogged = value;
    }
    public double bog_level
    {
        get => physics.BogLevel;
        set => physics.BogLevel = value;
    }
    public double settled_demand
    {
        get => physics.SettledDemand;
        set => physics.SettledDemand = value;
    }
    public double spinup
    {
        get => physics.Spinup;
        set => physics.Spinup = value;
    }
    public double climb_load
    {
        get => physics.ClimbLoad;
        set => physics.ClimbLoad = value;
    }
    public double front_hold
    {
        get => physics.FrontHold;
        set => physics.FrontHold = value;
    }
    public double tow_load
    {
        get => physics.TowLoad;
        set => physics.TowLoad = value;
    }
    public double engine_omega
    {
        get => physics.Omega;
        set => physics.Omega = value;
    }
    public double boost
    {
        get => physics.Boost;
        set => physics.Boost = value;
    }
    public int induction
    {
        get => physics.Induction;
        set => physics.Induction = value;
    }
    public double paddle
    {
        get => physics.Paddle;
        set => physics.Paddle = value;
    }
    public double coupling
    {
        get => physics.Coupling;
        set => physics.Coupling = value;
    }
    public double bump_rate
    {
        get => physics.BumpRate;
        set => physics.BumpRate = value;
    }
    public double rebound_rate
    {
        get => physics.ReboundRate;
        set => physics.ReboundRate = value;
    }
    public int livery = 0;
    public bool wear
    {
        get => physics.Wear;
        set => physics.Wear = value;
    }
    public double cutout
    {
        get => physics.Cutout;
        set => physics.Cutout = value;
    }
    public double kick
    {
        get => physics.Kick;
        set => physics.Kick = value;
    }
    public bool clutch_held
    {
        get => physics.ClutchHeld;
        set => physics.ClutchHeld = value;
    }
    public double damage
    {
        get => physics.Damage;
        set => physics.Damage = value;
    }
    // Cold pressures are per chassis. Keep the original three inflation presets
    // in the network build, then trim each axle in the local performance lab.
    public double clutch_heat
    {
        get => physics.Heat;
        set => physics.Heat = value;
    }
    public bool limp
    {
        get => physics.Limp;
        set => physics.Limp = value;
    }
    public double temperature
    {
        get => physics.Temperature;
        set => physics.Temperature = value;
    }
    public bool manual
    {
        get => physics.Manual;
        set => physics.Manual = value;
    }
    public bool clutch_pressed
    {
        get => physics.ClutchPressed;
        set => physics.ClutchPressed = value;
    }
    public double clutch
    {
        get => physics.Clutch;
        set => physics.Clutch = value;
    }
    public double engine_inertia
    {
        get => physics.EngineInertia;
        set => physics.EngineInertia = value;
    }
    public double shaft_torque
    {
        get => physics.Shaft;
        set => physics.Shaft = value;
    }
    public double wheel_reaction
    {
        get => physics.Reaction;
        set => physics.Reaction = value;
    }
    public double wheelbase
    {
        get => physics.Wheelbase;
    }
    public double pull
    {
        get => physics.Pull;
        set => physics.Pull = value;
    }
    public double watts
    {
        get => physics.Watts;
        set => physics.Watts = value;
    }
    public GArray ratios = RATIOS;
    public double gearing
    {
        get => physics.Gearing;
        set => physics.Gearing = value;
    }
    public double throttle_rate
    {
        get => physics.ThrottleRate;
    }
    public double torque_peak
    {
        get => physics.TorquePeak;
        set => physics.TorquePeak = value;
    }
    public double launch_slip
    {
        get => physics.LaunchSlip;
        set => physics.LaunchSlip = value;
    }
    public double air_drag
    {
        get => physics.AirDrag;
    }
    public double sag
    {
        get => physics.Sag;
    }
    public double travel
    {
        get => physics.Travel;
    }
    public double stiffness
    {
        get => physics.Stiffness;
    }
    public double damping
    {
        get => physics.Damping;
    }
    public double wheel_inertia
    {
        get => physics.WheelInertia;
        set => physics.WheelInertia = value;
    }
    public double body_reach
    {
        get => physics.BodyReach;
    }
    public double body_radius
    {
        get => physics.BodyRadius;
    }
    public string stunt
    {
        get => physics.Stunt;
        set => physics.Stunt = value;
    }
    public double stoppie
    {
        get => physics.Stoppie;
        set => physics.Stoppie = value;
    }
    public bool rear_balance
    {
        get => physics.RearBalance;
        set => physics.RearBalance = value;
    }
    public Vector2 air_hold
    {
        get => physics.AirHold;
        set => physics.AirHold = value;
    }
    public double air_carve
    {
        get => physics.Carve;
        set => physics.Carve = value;
    }
    public double touchdown
    {
        get => physics.Touchdown;
        set => physics.Touchdown = value;
    }
    public double landing_slide
    {
        get => physics.LandingSlide;
        set => physics.LandingSlide = value;
    }
    public Vector3 crash_velocity
    {
        get => physics.CrashVelocity;
        set => physics.CrashVelocity = value;
    }
    public Vector3 crash_spin
    {
        get => physics.CrashSpin;
        set => physics.CrashSpin = value;
    }
    public double crash_yaw
    {
        get => physics.CrashYaw;
        set => physics.CrashYaw = value;
    }
    public Vector3 body_contact
    {
        get => physics.BodyContact;
        set => physics.BodyContact = value;
    }
    public Vector3 scrub_velocity
    {
        get => physics.Scrub;
        set => physics.Scrub = value;
    }
    public double side_load
    {
        get => physics.SideLoad;
        set => physics.SideLoad = value;
    }
    public double mass
    {
        get => physics.Mass;
    }
    public double com
    {
        get => physics.Com;
    }
    public Vector3 inertia
    {
        get => physics.Inertia;
    }
    public Vector3 p
    {
        get => physics.Position;
        set => physics.Position = value;
    }
    public Basis basis
    {
        get => physics.Orientation;
        set => physics.Orientation = value;
    }
    public Vector3 v
    {
        get => physics.Velocity;
        set => physics.Velocity = value;
    }
    public Vector3 spin
    {
        get => physics.Spin;
        set => physics.Spin = value;
    }
    public GArray wheels = new GArray();
    public bool grounded
    {
        get => physics.Grounded;
        set => physics.Grounded = value;
    }
    public bool parked
    {
        get => physics.Parked;
        set => physics.Parked = value;
    }
    public Vector3 rest
    {
        get => physics.Rest;
        set => physics.Rest = value;
    }
    public double steer
    {
        get => physics.Steer;
        set => physics.Steer = value;
    }
    public double bar_input
    {
        get => physics.BarInput;
        set => physics.BarInput = value;
    }
    public double throttle
    {
        get => physics.Throttle;
        set => physics.Throttle = value;
    }
    public double brake
    {
        get => physics.Brake;
        set => physics.Brake = value;
    }
    public double tuck
    {
        get => physics.Tuck;
        set => physics.Tuck = value;
    }
    public double drift
    {
        get => physics.Drift;
        set => physics.Drift = value;
    }
    public double slide_control
    {
        get => physics.SlideControl;
        set => physics.SlideControl = value;
    }
    public double powerslide
    {
        get => physics.Powerslide;
        set => physics.Powerslide = value;
    }
    public double power_oversteer
    {
        get => physics.PowerOversteer;
        set => physics.PowerOversteer = value;
    }
    public double slip_angle
    {
        get => physics.SlipAngle;
        set => physics.SlipAngle = value;
    }
    public double pivot
    {
        get => physics.Pivot;
        set => physics.Pivot = value;
    }
    public double rpm
    {
        get => physics.Rpm;
        set => physics.Rpm = value;
    }
    public int gear
    {
        get => physics.Gear;
        set => physics.Gear = value;
    }
    public double air
    {
        get => physics.Air;
        set => physics.Air = value;
    }
    public double peak
    {
        get => physics.Peak;
        set => physics.Peak = value;
    }
    public double best_air
    {
        get => physics.BestAir;
        set => physics.BestAir = value;
    }
    public double last_air
    {
        get => physics.LastAir;
        set => physics.LastAir = value;
    }
    public double last_distance
    {
        get => physics.LastDistance;
        set => physics.LastDistance = value;
    }
    public Vector3 jump_origin
    {
        get => physics.JumpOrigin;
        set => physics.JumpOrigin = value;
    }
    public double impact
    {
        get => physics.Impact;
        set => physics.Impact = value;
    }
    public double total
    {
        get => physics.Total;
        set => physics.Total = value;
    }
    public double disabled
    {
        get => physics.Disabled;
        set => physics.Disabled = value;
    }
    public bool predicting
    {
        get => physics.Predicting;
        set => physics.Predicting = value;
    }
    public bool flying
    {
        get => physics.Flying;
        set => physics.Flying = value;
    }
    public double landing_time
    {
        get => physics.LandingTime;
        set => physics.LandingTime = value;
    }
    public double last_peak
    {
        get => physics.LastPeak;
        set => physics.LastPeak = value;
    }
    public double max_speed
    {
        get => physics.MaxSpeed;
        set => physics.MaxSpeed = value;
    }
    public int crash_count
    {
        get => physics.CrashCount;
        set => physics.CrashCount = value;
    }
    public int launch_count
    {
        get => physics.LaunchCount;
        set => physics.LaunchCount = value;
    }
    public double skid
    {
        get => physics.Skid;
        set => physics.Skid = value;
    }
    public double ride_time
    {
        get => physics.RideTime;
        set => physics.RideTime = value;
    }
    public double gear_wait
    {
        get => physics.ShiftDelay;
        set => physics.ShiftDelay = value;
    }
    public double pitch_input
    {
        get => physics.PitchInput;
        set => physics.PitchInput = value;
    }
    public double lean_input
    {
        get => physics.LeanInput;
        set => physics.LeanInput = value;
    }
    public bool air_assist
    {
        get => physics.AirAssist;
        set => physics.AirAssist = value;
    }
    // Front brake anchor for a standing burnout. Kept in the shared rider pose.
    // This constrains the chassis only. Every wheel uses the same sand solver.
    public bool digging
    {
        get => physics.Digging;
        set => physics.Digging = value;
    }
    public double rut_depth
    {
        get => physics.RutDepth;
        set => physics.RutDepth = value;
    }
    public double rut_gauge
    {
        get => physics.RutGauge;
        set => physics.RutGauge = value;
    }
    public double sand_work
    {
        get => physics.Work;
        set => physics.Work = value;
    }
    public double dust_load
    {
        get => physics.Dust;
        set => physics.Dust = value;
    }
    public double surface_pulse
    {
        get => physics.SurfacePulse;
        set => physics.SurfacePulse = value;
    }
    public double breakout
    {
        get => physics.Breakout;
        set => physics.Breakout = value;
    }
    public Vector3 launch_direction
    {
        get => physics.LaunchDirection;
        set => physics.LaunchDirection = value;
    }

    public Machine(Sand terrain) : this(terrain, MX) { }
    public Machine(Sand terrain, int model) : this(terrain, model, new GArray()) { }
    public Machine() { }
    public Machine(Sand terrain, int model, GArray setup_values)
    {
        sand = terrain;
        kind = Math.Clamp(model, MX, TRUCK);
        quad = kind != MX;
        GArray parts = new GArray { 0, 0, 0, 0, 0 };
        for (int i = 0; i < Math.Min(parts.Count, setup_values.Count); i++)
        {
            parts[i] = Math.Clamp(setup_values[i].AsInt32(), 0, PART_COUNTS[i].AsInt32() - 1);
        }
        tire = parts[0].AsInt32();
        motor = parts[1].AsInt32();
        power = parts[2].AsInt32();
        ratios = power == Machine.Power.UNLIMITED && caged() ? WIDE_RATIOS : RATIOS;
        suspension = parts[3].AsInt32();
        pressure = parts[4].AsInt32();
        wheels = physics.Setup(kind, tire, motor, power, suspension, pressure, RATED_WATTS[kind].AsDouble(), DRAWBAR[kind].AsDouble(), ratios.Select(item => item.AsDouble()).ToArray());
    }

    public static Machine Create(Sand terrain) => new(terrain);
    public static Machine Create(Sand terrain, int model) => new(terrain, model);
    public static Machine Create(Sand terrain, int model, GArray setup_values) => new(terrain, model, setup_values);
    public void equip(GArray options)
    {
        physics.Equip(options[0].AsInt32(), options[1].AsInt32(), options[2].AsInt32(), options[3].AsInt32(), options[4].AsInt32(), options[5].AsInt32(), options[6].AsBool());
        livery = options[7].AsInt32();
        if (options.Count >= 10)
        {
            inflate(options[8].AsInt32(), options[9].AsInt32());
        }
    }

    public void inflate(int front, int rear)
    {
        physics.Inflate(front, rear);
    }

    public string fault()
    {
        if (!wear)
        {
            return "";
        }
        if (cutout > 0.0)
        {
            return string.Format(CultureInfo.InvariantCulture, "COOLING   {0:F1} S", cutout);
        }
        if (limp)
        {
            return "LIMP MODE   /   SERVICE";
        }
        foreach (Variant wValue in wheels)
        {
            Tire w = wValue.As<Tire>();
            if (w.failure)
            {
                return (w.front ? "FRONT" : "REAR") + " DAMPER   /   SERVICE";
            }
        }
        if (clutch_heat > .72)
        {
            return "CLUTCH HOT   /   LIFT";
        }
        return "";
    }

    public Vector2 dyno(double revs)
    {
        return physics.Dyno(revs, watts, induction, kind == UTV);
    }

    public void service()
    {
        physics.Service();
    }

    public bool caged()
    {
        return kind == RAIL || kind == UTV || kind == TRUCK;
    }

    public void spawn(Vector2 pos) => spawn(pos, 0.0);
    public void spawn(Vector2 pos, double yaw)
    {
        _stranding = default;
        physics.Spawn(sand.soil, pos, yaw);
    }

    public void bury_for_rescue()
    {
        physics.Bury(sand.soil);
    }

    public void recover()
    {
        physics.Recover(sand.soil);
    }

    public double speed()
    {
        return v.Length() * 3.6;
    }

    public double compression(int i)
    {
        return wheels[i].As<Tire>().compression;
    }

    public bool shift(int direction)
    {
        return physics.Shift(direction);
    }

    public double _axle_rate()
    {
        return physics.AxleRate;
    }

    public void sample_rut(double dt)
    {
        physics.SampleRut(dt);
    }

    public double _drive(double dt, double forward_speed, bool reverse, double corner_load)
    {
        return physics.DriveAxle(dt, forward_speed, reverse, corner_load);
    }

    public void step(double dt, double gas, double stopping, double turn, double pitch, double roll, bool slide)
    {
        physics.Tick(sand.soil, dt, gas, stopping, turn, pitch, roll, slide);
    }

    public double drift_angle()
    {
        return physics.DriftAngle();
    }

    public void collide(Machine other)
    {
        physics.Resolve(other.physics);
    }

    public void breach_hit(Vector3 direction)
    {
        physics.Breach(direction);
    }

    public void _crash(Vector3 incoming, Vector3 rotation)
    {
        physics.Crash(incoming, rotation);
    }
}
