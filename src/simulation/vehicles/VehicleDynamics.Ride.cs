using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

/// <summary>How a machine drives. An engine, two brakes, springs, one tire rule and a
/// rider push on it, each the same way at any speed and in any slide.</summary>
public partial class VehicleDynamics
{
    // Hands and feet on the controls. Drift is the lever that holds the rear wheels.
    public double Throttle { get; set; }
    public double Brake { get; set; }
    public double Drift { get; set; }
    public double BarInput { get; set; }
    public double PitchInput { get; set; }
    public double LeanInput { get; set; }
    public double Tuck { get; set; }
    public double Steer => BarInput * Handlings[_kind].Lock;
    // What the camera, the spray, the rider's pose and the score read.
    public double SlipAngle { get; set; }
    public double SlideControl { get; set; }
    public double Powerslide { get; set; }
    public double FrontHold { get; set; }
    public double SideLoad { get; set; }

    // One row for each machine. Lock is how far the bars turn the front wheel. Edge is
    // how well the front tire holds sideways, against what it holds ahead, and Tail the
    // same for the rear one. The further Tail is above Edge, the wider the machine turns
    // and the harder it is to spin. Loose is what the drift lever leaves of Tail. Fold
    // is how soon the tires slide under a cage that comes up on one side, so that it
    // never trips on flat sand. Give is how far loose sand is sheared under a tire
    // before it holds, in metres. The further, the more the machine floats. Swing is how
    // much heavier it is to turn round than its parts are, so that a slide grows and
    // ends slowly enough for a thumb to catch it. Brace is what holds the body level
    // across an axle besides its bar, as a share of the spring, and Level the same from
    // the front axle to the rear one, so that the gas does not sit it on its tail. Arms
    // is how steeply the rear ones climb towards the frame. That share of a wheel's push
    // goes through them and not through its spring, or a tire that lets go and bites again
    // sets the tail swinging. Drive is the pull at the wheel against the rated one, Split
    // the share of it that goes to the front axle, and Cut how much of a wheel's own a
    // driver takes from the inner and gives to the outer one in a turn. Then what the
    // brakes hold in front and behind, in newton metres, and what the drift lever holds
    // behind. The rear one is weak, since a rear wheel that locks under full braking lets
    // the tail come round. Ease is the share of the front brake a rider lets go of with
    // the bars all the way over, because a turned wheel that brakes pushes the nose out of
    // the bend.
    // Reach is how far a leaning rider moves the centre of mass of the whole to the
    // front or the back, and Hang how far to a side, in metres. Hold is the strongest
    // torque they keep a machine on two wheels upright with, as a share of its weight
    // on its height.
    private readonly record struct Handling(double Lock, double Edge, double Tail, double Loose, double Fold, double Give, double Swing,
        double Brace, double Level, double Arms, double Drive, double Split, double Cut, double Front, double Ease, double Rear, double Lever,
        double Reach, double Hang, double Hold);
    private static readonly Handling[] Handlings =
    [
        new(.5, .95, 1.4, 1.2, 0, .06, 2.3, 0, 0, 0, 1.07, 0, 0, 500, .8, 50, 450, .35, 0, 4),
        new(.44, .85, 1.3, .8, 0, .024, 1.5, .6, 0, 0, 1, 0, 0, 400, .6, 120, 260, .28, .32, 0),
        new(.52, .88, 1.65, .8, 60, .012, 1.6, .5, .7, 0, 1, 0, .7, 785, .6, 280, 400, 0, 0, 0),
        new(.46, .9, 1.55, .9, 0, .026, 1.5, 0, 0, 0, .85, 0, 0, 270, .6, 60, 180, .32, .3, 0),
        new(.515, .8, 1.3, .75, 60, .012, 1.7, .5, .5, .3, 1, .25, .6, 1150, .6, 380, 600, 0, 0, 0),
        new(.45, .75, 1.5, .8, 60, .012, 1.8, .4, .2, 0, .92, 0, .6, 2500, .6, 850, 2400, 0, 0, 0)
    ];

    // What the stick does in the air, one row for each machine. Throw is how hard it turns
    // the machine over, round and to a side, in rad/s², and Whirl the fastest, in rad/s.
    // The heavier a machine, the less of both. Nose and Catch are how soon a turn of the
    // nose and a tilt end close to upright. Tilt is how much of a turn of the nose tilts
    // the machine as well, less in a cage, or a stick held over after a crest lays it on
    // its side. Drag is what a quick turn loses more than a slow one. Room is how high up
    // a cage must be before all of that takes hold, in metres. So it flips off a jump, but
    // a stick held over in the whoops does not throw it on its roof, and one that rolls
    // over the ground rolls on.
    private readonly record struct Flight(Vector3 Throw, double Whirl, double Nose, double Catch, double Tilt, double Drag, double Room);
    private static readonly Flight[] Flights =
    [
        new(new(16, 7, 9), 5, 9, 9, 1, 0, 0),
        new(new(12, 5, 6.4f), 4, 6, 6, 1, 0, 0),
        new(new(10, 1.8f, 5.8f), 3.7, 1.5, 6, .65, 1.5, 2.5),
        new(new(13, 6, 7), 4.4, 7, 7, 1, 0, 0),
        new(new(11, 2.2f, 6.3f), 3.9, 1.6, 6, .65, 1.5, 2.5),
        new(new(7.5f, 1.3f, 5), 3.2, 1.3, 5.5, .65, 1.5, 2.5)
    ];
    // What a flip loses in a second once the rider lets it be, half of it in .45 s.
    private const double Fade = 1.54;
    // Revs above idle at which the centrifugal clutch holds all the engine gives.
    private const double Engage = 520;

    // These readings all follow from the motion and the controls.
    internal void Observe()
    {
        var nose = new Vector3(Orientation.Z.X, 0, Orientation.Z.Z).Normalized();
        SlipAngle = Contacts == 0 ? 0 : Atan2(Velocity.Dot(Vector3.Up.Cross(nose)), Max(2, Velocity.Dot(nose)));
        SlideControl = Smooth(.1, .5, Abs(SlipAngle));
        Powerslide = SlideControl * Smooth(.18, .65, Throttle);
        FrontHold = Contacts == 0 ? 0 : Max(0, Throttle) * Brake * (1 - Smooth(2, 6, Abs(Velocity.Dot(Orientation.Z))));
    }

    // Hands and feet take a moment to follow the player. Nothing else stands
    // between the stick and the wheel.
    private void Handle(double gas, double stop, double turn, double pitch, double roll, bool lever)
    {
        ref readonly var handling = ref Handlings[_kind];
        // At a standstill the brake turns into reverse.
        double back = Grounded && !ClutchPressed ? Max(0, 1 - 5 * gas) * (1 - Smooth(.1, .5, _speed)) : 0;
        gas -= stop * back * Clamp(1 + _speed / 7, 0, 1);
        Throttle = Mathf.MoveToward(Throttle, gas, _dt * (gas > Throttle ? ThrottleRate : 6));
        Brake = Mathf.MoveToward(Brake, stop * (1 - back), _dt * 9);
        Drift = Mathf.MoveToward(Drift, lever ? 1 : 0, _dt * 9);
        PitchInput = Mathf.MoveToward(PitchInput, pitch, _dt * 5);
        LeanInput = Mathf.MoveToward(LeanInput, roll, _dt * 6);
        BarInput = Mix(BarInput, -turn, 1 - Exp(-_dt * 10));
        Tuck = Mix(Tuck, Clamp(Abs(_speed) / 35 + pitch * .38, 0, 1), _dt * 6);
        // Whoever sits in a cage has no weight to throw about. They hold the wheel on the
        // inside of the turn with a brake of its own, and its pull goes to the other one.
        // From a stand they let both pull first. The faster the tail comes round, the more
        // they let go of the inner wheel and hold the outer one instead. They watch a point
        // far behind the machine, which tells them early, or the tail would swing from side
        // to side.
        double pace = Velocity.Length(), tail = (Velocity - Spin.Cross(Orientation.Z) * 12).Dot(Orientation.X);
        _cut = handling.Cut * Clamp(BarInput * Min(2, pace / 3) + tail * pace / 150, -1, 1);
        // Gas, brake and a turned wheel together are a donut. On four wheels nobody stands
        // on the pedal for that, they pull the lever.
        double round = _quad ? Max(0, Throttle) * Abs(BarInput) : 0;
        _pedal = Brake * (1 - round);
        _lever = Drift + (1 - Drift) * Brake * round;
    }

    // The share of its pull that the driver takes from the left wheel of an axle and gives
    // to the right one, and how far the brake and the drift lever are pulled.
    private double _cut, _pedal, _lever;

    // The gas opens the engine, and what the crank gives reaches the axle through
    // a clutch that slips until the revs have come up.
    private double Engine(SandSimulation sand)
    {
        var rear = _wheels[^1];
        double axle = 0, spread = 0, direction = Throttle < 0 ? -1 : 1;
        // Nobody balances four wheels on two. A nose that keeps coming up takes the
        // hand off the gas, unless they mean to lift it.
        double risen = _quad ? Rearing(Surface.Normalized()) / .6 - 1 : 0;
        double gas = Abs(Throttle) * (1 - Clamp(risen, 0, 1) * (1 - Max(0, -Meant(PitchInput))));
        // Nor can anybody in a cage lean over the front wheels to hold it on the brake. They
        // ease the gas as it gets away.
        if (Caged) gas *= 1 - _pedal * Min(1, Abs(_speed) / 4);
        foreach (var w in _wheels)
        {
            double share = Share(w);
            axle += share * w.speed;
            spread += share * share;
        }
        if (!Manual && !ClutchPressed && ShiftDelay <= 0 && Grounded)
        {
            // Three long pulls instead of six short ones. Spinning wheels alone do
            // not ask for the next one, or it would drop back at once.
            Gear += Gear & 1;
            double revs = Abs(axle) * _ratios[Gear] * Gearing * RpmPerRad;
            if (revs > 9050 && Gear < 6 && _speed / rear.radius * _ratios[Gear + 2] * Gearing * RpmPerRad > 2100)
            {
                Gear += 2;
                ShiftDelay = .155;
            }
            else if (revs < 2000 && Gear > 2)
            {
                Gear -= 2;
                ShiftDelay = .145;
            }
        }
        double ratio = _ratios[Gear] * Gearing, coupled = axle * direction * ratio;
        // The pull speeds up the machine and the crank with it.
        double geared = ratio / rear.radius;
        double limit = Handlings[_kind].Drive * Pull * (Mass + EngineInertia * geared * geared) / geared;
        // Part open, a throttle chokes the engine more the faster it turns, so a
        // steady gas keeps a steady pace.
        double air = Snorkel(sand) * gas / (gas + (1 - gas) * Omega / (2 * Idle));
        double burn = ShiftDelay > 0 ? 0 : air * Breath(gas, coupled) * Min(limit, Crank(Omega, Watts)) * (1 - Smooth(9330, 10250, Rpm));
        double drag = (.1 * (1 - gas) + .02) * limit * (Omega - Idle) / TorquePeak;
        Omega += (burn - drag) * _dt / EngineInertia;
        Clutch = ClutchPressed ? 0 : Clamp((Omega - Idle) / Engage, 0, 1);
        double held = 1.1 * limit * Clutch * _dt;
        double inverse = 1 / EngineInertia + ratio * ratio * spread / WheelInertia;
        double passed = Clamp((Omega - coupled) / inverse, -held, held);
        Omega = Clamp(Omega - passed / EngineInertia, Idle, 1080);
        Rpm = Omega * RpmPerRad;
        return Shaft = direction * passed * ratio / _dt;
    }

    // What one wheel gets of the torque. The differentials share it out the same
    // however fast each wheel turns, but for a driver who holds one of them. A brake
    // held against the engine lets go of the front axle.
    private double Share(Tire w)
    {
        ref readonly var handling = ref Handlings[_kind];
        double lead = handling.Split * (1 - _pedal);
        return (w.front ? lead : 1 - lead) / (_quad ? 2 : 1) * (1 - _cut * Sign(w.anchor.X));
    }

    // The share of the torque that boost, heat and damage leave.
    private double Breath(double gas, double coupled)
    {
        bool blower = Induction == 2;
        double output = 1;
        if (Turbo || Induction != 0)
        {
            double target = gas * (blower ? Smooth(800, 3000, Rpm) : Smooth(1800, 5100, Rpm) * (.18 + .82 * Clutch));
            double response = blower ? 28 : target > Boost ? 5.7 : gas < .18 ? 9.1 : 3.4;
            Boost = Mix(Boost, target, 1 - Exp(-_dt * response));
            output = Delivery(Boost, Induction, Turbo);
        }
        if (!Wear) return output;
        double slipping = Smooth(85, 540, Abs(Omega - coupled)) * Clutch * gas;
        Heat = Clamp(Heat + _dt * (.087 * slipping - .049 - .03 * Smooth(6, 26, Abs(_speed))), 0, 1);
        if (Cutout > 0) return 0;
        double left = (1 - .36 * Smooth(113, 142, Temperature) - Damage * .38) * (1 - .42 * Smooth(.65, 1, Heat));
        return output * (Limp ? Min(.36, left) : left);
    }

    // What a rider does with their body. On the ground they can only move their
    // weight and keep the machine upright. In the air they turn it. One passes
    // into the other as the ground stops carrying the machine.
    private void Steady(Vector3 local, double high)
    {
        ref readonly var handling = ref Handlings[_kind];
        var basis = Orientation;
        double weight = Mass * Gravity, borne = 0, roll = 0;
        foreach (var w in _wheels)
        {
            borne += w.force;
            roll += w.compression * w.anchor.X;
        }
        borne += Max(0, _push.Y);
        double footing = Min(1, 1.5 * (borne / weight + Buoyed));
        // All that pushes but the weight, the wind and wheels in the air.
        var ground = Force + Vector3.Up * (float)weight + Velocity * Velocity.Length() * (float)AirDrag - _hanging;

        // Weight: a rider leans as far to the front or the back as the stick says,
        // level with what they feel as down, so forward and low under power. What
        // that leaves them they use against a nose or a tail that comes up, a hand's
        // breadth for every degree or two. And they sit so that both wheels carry,
        // back when the brakes push and, in a turn, forward when the engine does,
        // far over a front brake that has to hold it. On a straight, unless they mean
        // to lift the nose, they also lean into a pull that is a quarter stronger than
        // the machine holds down by itself, and then a little further over the bars.
        // One thumb steers and leans, so a little of one within the other is not meant.
        var plane = Surface.Normalized();
        double down = Max(.3 * weight, ground.Dot(plane)), push = ground.Dot(basis.Z) / down;
        double meant = Meant(PitchInput * (1 - .6 * Abs(BarInput)));
        double hard = (1 - Abs(BarInput)) * (1 + Min(0, meant)) * Max(0, Com * push + 1.25 * _wheels[^1].anchor.Z);
        double shift = handling.Reach * meant + (1 - .55 * Abs(meant)) * Rearing(plane)
            + (1 - Abs(meant)) * Com * push * (push < 0 ? 1 : Abs(BarInput) + 2 * Brake) + hard;
        shift = Clamp(shift, -handling.Reach, handling.Reach + Min(hard, .3 * handling.Reach));
        Moment -= (basis.X.Cross(ground).Normalized() * (float)shift).Cross(ground);
        if (handling.Hang > 0)
        {
            // On four wheels they hang off to the inside of a turn and over a side
            // that comes up. It takes more than the weight of a body to do that, so
            // the thrust turns the machine round what they shift only by half.
            double half = _wheels[0].anchor.X, heel = Asin(Clamp(basis.X.Dot(plane), -1, 1)) + roll / (4 * half * half);
            double aside = ground.Dot(basis.X) / down;
            double hang = 4 * heel + .6 * Spin.Cross(basis.X).Dot(plane) + handling.Hang * (aside / (Abs(aside) + .3) - LeanInput);
            hang = Clamp(hang, -handling.Hang, handling.Hang);
            Moment -= (ground.Cross(basis.Z).Normalized() * (float)hang).Cross(ground - basis.Z * (.5f * ground.Dot(basis.Z)));
        }

        // Balance: a rider tips the machine into the push of the ground, so that it
        // neither falls into the turn nor out of it, and a little ahead of it into
        // the turn the bars ask for. Tires that slip make that turn wider the faster
        // it goes, and water gives none worth leaning into. They right it like a damped
        // spring that swings 1.4 times a second, and a harder blow than Hold throws the
        // machine over.
        double needed = Atan2(ground.Dot(plane.Cross(basis.Z).Normalized()), down);
        double asked = Atan(_speed * Abs(_speed) * Tan(Steer) / (Gravity * (Wheelbase + .05 * _speed * _speed)));
        double lean = needed + Clamp(asked - needed, -.3, .3) * (1 - Min(1, Buoyed)) - LeanInput * .16;
        double bank = Asin(Clamp(-basis.X.Dot(plane), -1, 1));
        double most = handling.Hold * weight * Com * footing;
        double wanted = Inertia.Z * ((bank - lean) * 76 - local.Z * 10.9);
        Moment += basis.Z * (float)Clamp((wanted - Moment.Dot(basis.Z)) * footing, -most, most);

        // Air: the stick turns the machine, up to the fastest a rider can, and the
        // turn fades when it is let go. Neither wheels nor one turn on another take
        // a hand in it. Bars that turn the nose tilt the machine as well, as a
        // spinning front wheel does, less the further it already lies over that way.
        // Close to upright a rider catches a tilt and a turn of the nose much
        // sooner, half as soon while they lean on purpose. Close to the ground the stick
        // does nothing to a cage.
        ref readonly var flight = ref Flights[_kind];
        double room = flight.Room > 0 ? Clamp(high / flight.Room, 0, 1) : 1, bars = Shaped(BarInput);
        bars += Abs(bars) * basis.X.Y;
        var held = new Vector3((float)Shaped(PitchInput), (float)bars, (float)(Shaped(LeanInput) - flight.Tilt * bars)) * (float)room;
        double free = 1 - .5 * Abs(LeanInput), level = Pow(Max(0, basis.Y.Y), 4);
        var caught = new Vector3(0, (float)(flight.Nose * free * level), (float)(flight.Catch * Max(.15, room) * free * level));
        double fade = Fade + flight.Drag * room * local.Length();
        var fading = Vector3.One * (float)fade + held.Abs() * (flight.Throw / (float)flight.Whirl - Vector3.One * (float)fade) + caught;
        var turning = Inertia * (held * flight.Throw - local * fading) * (float)(1 - footing);
        Moment += basis * (turning + local.Cross(Inertia * local));

        double incline = Asin(Clamp(basis.Z.Dot(plane), -1, 1));
        Stunt = !Caged && Fronts == 0 && incline > .224 && _wheels[^1].force > 0 ? "Wheelie"
            : !Caged && Fronts > 0 && Fronts == Contacts && Brake > .1 && incline < -.25 ? "Stoppie" : "";
    }

    // How far a rider goes forward against a nose that comes up off the ground, or
    // back against a tail, in metres.
    private double Rearing(Vector3 plane)
    {
        double lift = 0;
        foreach (var w in _wheels) lift += w.front ? w.compression : -w.compression;
        lift = Asin(Clamp(Orientation.Z.Dot(plane), -1, 1)) + lift * 2 / _wheels.Length / Wheelbase;
        return 4 * lift + .6 * Spin.Cross(Orientation.Z).Dot(plane);
    }

    private static double Shaped(double stick) => stick * Abs(stick);
    private static double Meant(double stick) => Sign(stick) * Max(0, Abs(stick) - .3) / .7;
}
