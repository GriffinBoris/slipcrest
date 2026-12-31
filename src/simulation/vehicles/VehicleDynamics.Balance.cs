using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    // What keeps a machine level besides its springs. A rider hangs off a bike
    // or a quad and leans it into the turn. Belted into a cab nobody can, so
    // there the springs and bars carry the roll and move load to the outside.
    // Legs is how well a rider on the pegs soaks up the pitching of the machine,
    // the better the less it weighs. Rise is what standing up adds
    // to the height of the whole, in kilogram metres. On a bike the rider is
    // half up already.
    private readonly record struct Poise(double Lean, double Hold, double Damp, double Legs, double Rise);
    private static readonly Poise[] Poises =
    [
        new(.92, 76, 10.9, 1, 16), new(.14, 51, 6.1, 3, 31), new(0, 26, 3, 0, 0),
        new(.14, 44, 5, 4, 31), new(0, 30, 3, 0, 0), new(0, 28, 3, 0, 0)
    ];

    // The tires turn the machine and bring it back in line. The rider only
    // steadies how fast the body swings against its own path, firmly on hard
    // ground and hardly at all where sand, mud or water gives nothing to hold on to.
    // Hips and pegs throw the tail a little with the bars, more under full power
    // or with a light front, and stop once it is well out. Afloat they find nothing
    // to push against.
    private double YawAcceleration(double path, double angular)
    {
        ref readonly var hold = ref Holds[_kind];
        double settle = Mix(hold.Settle, hold.Float, Max(_flow, Smooth(.2, .8, Buoyed))) * Smooth(1, 6, _turn.GroundSpeed);
        settle *= (1 + .6 * _turn.Pace) * (1 - .6 * _mire);
        double front = _quad ? (_wheels[0].force + _wheels[1].force) / 2 : _wheels[0].force;
        double thrown = Max(Max(Smooth(.5, 1, Throttle), _mire), 1 - Smooth(.1, .7, front / _rest));
        double swing = BarInput * hold.Swing * (.3 + .7 * thrown) * (1 - .5 * _turn.Pace) * (1 - Min(1, Buoyed));
        swing *= 1 - Smooth(.2, .6, -SlipAngle * Sign(BarInput)) * (1 - .5 * Pivot);
        double acceleration = (path + swing - angular) * settle;
        if (Fronts == 0) acceleration += (BarInput * 1.2 - angular) * 3 * (1 - Min(1, Buoyed));
        return acceleration;
    }

    // Whoever leans moves the centre of mass, and everything the ground does to
    // the wheels turns the machine about that new place. The harder it brakes
    // or drives, the more the same lean lifts.
    private void Shift(Basis basis, double ahead, double up)
    {
        var ground = Force + Vector3.Up * (float)(_mass * Gravity);
        Moment -= (basis.Z * (float)ahead + basis.Y * (float)up).Cross(ground);
    }

    // Resolve rider lean against the actual support plane and tire moments.
    public string Balance(SandSimulation sand, Transform3D pose, Vector3 v, Vector3 spin, Vector3 local,
        Vector3 inertia, bool caged)
    {
        var basis = pose.Basis;
        SideLoad = Max(BankLoad, SideLoad - 4.1 * _dt);
        double trip = Smooth(.24, .83, SideLoad);
        trip *= 1 - Sliding * .85 * (1 - Smooth(.56, .87, Abs(SlipAngle)));
        var plane = Surface.Normalized();
        var upright = Vector3.Up.Lerp(plane, _quad ? .62f : .28f).Normalized();
        double bank = Asin(Clamp(basis.X.Dot(upright), -1, 1));
        // Lean into the side force the ground really gives. Asking for the lean
        // of a level turn lays a machine flat when a slope holds less.
        var left = new Vector3(basis.X.X, 0, basis.X.Z).Normalized();
        // At a walk that force comes from the rider's own rocking, and following
        // it would keep the machine swaying from side to side.
        double lateral = (double)Force.Dot(left) / _mass * _follow * Smooth(.8, 4, Abs(_speed));
        ref readonly var poise = ref Poises[_kind];
        double aim = (-Atan(lateral / 9.81) + LeanInput * .16) * poise.Lean;
        double balance = Clamp(aim - bank, -.76, .76) * poise.Hold - local.Z * poise.Damp;
        double roll = (double)Moment.Dot(basis.Z) / inertia.Z;
        if (!_quad)
        {
            balance -= Clamp(roll, -32, 32) * .79;
        }
        else
        {
            double stabilizer = (.41 + .12 * _turn.Rack) * _turn.Pace * (.55 + .45 * _turn.Press);
            balance -= roll * stabilizer;
        }
        // Whoever balances a machine pushes against the ground or the water under
        // its tires, and has nothing to push against while they skip.
        double borne = 0;
        foreach (var w in _wheels) borne += w.force;
        double footing = Min(1, 1.5 * (borne / (_mass * Gravity) + Buoyed));
        balance *= footing;
        // Hanging off the bars of a machine on its tail leaves no legs to spare.
        double legs = poise.Legs * footing * Smooth(.5, .95, basis.Y.Y);
        Moment -= basis.X * inertia.X * (float)(local.X * legs);
        Moment += basis.Z * inertia.Z * (float)balance * (float)(1 - .93 * trip);
        Moment += basis.Y * inertia.Y * (float)YawAcceleration(lateral / Max(4, _turn.GroundSpeed), local.Y);

        var axis = basis.X * inertia.X;
        double incline = Asin(Clamp(basis.Z.Dot(plane), -1, 1));
        double weight = PitchInput;
        if (!caged && FrontHold > 0)
        {
            // Holding the front brake with the rear spinning, a rider leans over
            // the bars to pin the front and kicks the tail round with one leg. The
            // wide footrests of a quad give it a longer lever.
            weight = Min(1, weight + .8 * FrontHold);
            Moment += basis.Y * (float)((_quad ? 650 : 500) * Clamp(1.8 * BarInput - local.Y, -1, 1) * FrontHold * Abs(BarInput) * footing);
        }
        // With the tail high over the front wheel nobody keeps hanging over the
        // bars. The hips go back.
        weight -= 1.2 * Smooth(.4, .95, -incline) * Max(0, weight);
        // To pull the front up a rider stands and hangs back, then sinks as it
        // comes. From there arms and legs soak up the swing.
        double raised = Smooth(.15, .45, incline);
        double stand = weight > 0 ? weight : -1.6 * weight * (1 - raised);
        Moment -= axis * (float)(local.X * (1.55 + (RearBalance ? 4 * raised : 0)));
        Shift(basis, weight * .43 * inertia.X / _mass, stand * poise.Rise / _mass);
        // Water takes hold of a machine low down and would throw whoever rides it over
        // the bars. They hang back against that, as far as arms and legs reach,
        // until the front comes up.
        double hung = caged ? 0 : (1 - raised) * Min(50 / _mass, (Com - _wheels[0].radius) * Max(0, _held) / (_mass * Gravity));
        Moment -= basis.X * (float)(hung * (Force + Vector3.Up * (float)(_mass * Gravity)).Length());
        if (Fronts == 0 && v.Y < 2)
        {
            double rise = basis.Z.Dot(sand.Support(pose.Origin.X, pose.Origin.Z, pose.Origin.Y));
            double threat = Smooth(.19, .46, rise) * Smooth(10, 22, Abs(_speed));
            double neutral = _quad ? .085 : .066;
            double correction = Clamp((rise - neutral) * (19 + threat * 19) - local.X * (3.2 + 3.7 * threat), 0, 12 + threat * 15);
            Moment += axis * (float)correction * (float)Smooth(.03, .16, rise) * (float)Smooth(-.6, -.08, PitchInput);
        }
        bool canLift = !caged;
        RearBalance = canLift && Fronts == 0 && PitchInput < -.27;
        string stunt = "";
        if (canLift && Fronts == 0 && incline > .224 && _wheels[^1].force > 0) stunt = "Wheelie";
        if (canLift && Fronts > 0 && Fronts == Contacts && Brake > .1 && incline < -.25) stunt = "Stoppie";
        Twist = _twisting = default;
        return stunt;
    }

    public bool Supported(SandSimulation sand, Transform3D pose, bool rear)
    {
        bool supported = false;
        foreach (var w in _wheels)
        {
            if (w.front != rear)
            {
                supported |= w.contact && w.force > 0;
                continue;
            }
            var axle = w.anchor + Vector3.Up * (float)w.compression;
            if (_kind == 0 && w.front) axle.Z = (float)(axle.Z - .19 * w.compression);
            var center = pose * axle;
            double distance = center.Y - sand.Height(center.X, center.Z, center.Y);
            if (distance * sand.Normal(center.X, center.Z, y: center.Y).Y < w.radius + .025) return false;
        }
        return supported;
    }
}
