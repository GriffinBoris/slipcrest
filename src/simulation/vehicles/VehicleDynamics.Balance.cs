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
    private readonly record struct Poise(double Lean, double Hold, double Damp);
    private static readonly Poise[] Poises =
    [
        new(.92, 76, 10.9), new(.14, 51, 6.1), new(0, 30, 4), new(.14, 44, 5), new(0, 38, 4), new(0, 36, 4)
    ];

    // The tires turn the machine. The rider only sets how fast the body may
    // swing against its own path. With the bars straight they hold the heading
    // and line the machine up with its path once it is clearly sliding. The
    // hips steer a raised front wheel. Slick mud gives little to hold on to, so
    // there a slide takes longer to gather up.
    private double YawAcceleration(double path, double angular)
    {
        double settle = Mix(48, Holds[_kind].Settle * Smooth(1, 6, _turn.GroundSpeed), _follow) * (1 - .6 * _mire);
        double align = SlipAngle * 4 * Smooth(.02, .07, Abs(SlipAngle)) * (1 - _turn.Rack) * Smooth(1, 6, _speed) * (1 - .8 * _mire);
        double acceleration = (path + _swing + align - angular) * settle;
        if (Fronts == 0) acceleration += (BarInput * 1.2 - angular) * 3;
        return acceleration;
    }

    // Resolve rider lean against the actual support plane and tire moments.
    // On a crossed-up landing the tires regain purchase over several ticks.
    public string Balance(SandSimulation sand, Transform3D pose, Vector3 v, Vector3 spin, Vector3 local,
        Vector3 inertia, double landingSlide, double touchdown, bool caged, bool clutchPressed)
    {
        var basis = pose.Basis;
        SideLoad = Max(BankLoad, SideLoad - 4.1 * _dt);
        double recovery = Smooth(0, .46, landingSlide);
        double trip = Smooth(.24, .83, SideLoad) * (1 - .87 * recovery);
        trip *= 1 - Sliding * .85 * (1 - Smooth(.56, .87, Abs(SlipAngle)));
        var plane = Surface.Normalized();
        var upright = Vector3.Up.Lerp(plane, _quad ? .62f : .28f).Normalized();
        double bank = Asin(Clamp(basis.X.Dot(upright), -1, 1));
        // Lean into the side force the ground really gives. Asking for the lean
        // of a level turn lays a machine flat when a slope holds less.
        var left = new Vector3(basis.X.X, 0, basis.X.Z).Normalized();
        double lateral = (double)Force.Dot(left) / _mass * _follow;
        ref readonly var poise = ref Poises[_kind];
        double aim = (-Atan(lateral / 9.81) + LeanInput * .16) * poise.Lean;
        double balance = Clamp(aim - bank, -.76, .76) * poise.Hold - local.Z * poise.Damp;
        double roll = (double)Moment.Dot(basis.Z) / inertia.Z;
        if (!_quad)
        {
            double brace = Mix(32, 113, recovery);
            balance -= Clamp(roll, -brace, brace) * Mix(.79, .96, recovery);
        }
        else
        {
            double stabilizer = (.41 + .12 * _turn.Rack) * _turn.Pace * (.55 + .45 * _turn.Press);
            balance -= roll * Mix(stabilizer, .73, recovery);
        }
        Moment += basis.Z * inertia.Z * (float)balance * (float)(1 - .93 * trip);
        Moment += basis.Y * inertia.Y * (float)YawAcceleration(lateral / Max(4, _turn.GroundSpeed), local.Y);

        if (Digging && Fronts > 0 && Contacts > Fronts)
        {
            var rear = _wheels[^1];
            if (_quad && _wheels[2].force > rear.force) rear = _wheels[2];
            double shove = Smooth(2, 15, rear.shear) * Smooth(0, .7, rear.force / _leg.Load);
            Pivot = BarInput * shove * (1 - .72 * Buried) * Smooth(.25, .9, Throttle) * Min(1.37, 1.66 / Wheelbase);
            double torque = Clamp((Pivot - spin.Y) * 14, -10, 10) - (double)Moment.Y / inertia.Y;
            var moment = Moment;
            moment.Y = (float)(moment.Y + inertia.Y * Clamp(torque, -18, 18));
            Moment = moment;
        }
        var axis = basis.X * inertia.X;
        Moment += axis * (float)(PitchInput * 4.2 - local.X * 1.55);
        if (Fronts == 0 && !RearBalance && !Digging && Breakout <= 0 && v.Y < 2)
        {
            double rise = basis.Z.Dot(sand.Support(pose.Origin.X, pose.Origin.Z));
            double threat = Smooth(.19, .46, rise) * Smooth(10, 22, Abs(_speed));
            double neutral = _quad ? .085 : .066;
            double correction = Clamp((rise - neutral) * (19 + threat * 19) - local.X * (3.2 + 3.7 * threat), 0, 12 + threat * 15);
            Moment += axis * (float)correction * (float)Smooth(.03, .16, rise) * (float)Smooth(-.6, -.08, PitchInput);
        }
        if (Breakout > 0 && !Digging)
        {
            double lip = Max(0, basis.Z.Dot(sand.Support(pose.Origin.X, pose.Origin.Z)) - .057);
            double counter = Max(0, lip * 27 - local.X * 4.6);
            Moment += axis * (float)counter * (float)Smooth(0, .7, Breakout) * (float)(1 + Min(0, PitchInput));
        }
        double incline = Asin(Clamp(basis.Z.Dot(plane), -1, 1));
        bool canLift = !caged && !Digging && touchdown <= 0;
        if (canLift && Contacts > Fronts && !clutchPressed && Throttle > .29 && Brake < .18 &&
            PitchInput < -.27 && (_speed > .55 || RearBalance)) RearBalance = true;
        else if (Fronts > 0 || !canLift) RearBalance = false;
        string stunt = "";
        if (RearBalance)
        {
            var rear = _wheels[^1];
            var hub = basis * (rear.anchor + Vector3.Up * (float)rear.compression);
            var line = basis.X.Cross(Vector3.Up).Normalized();
            double over = 1 - Smooth(-.11, .11, -hub.Dot(line));
            double pull = Smooth(.26, 1, -PitchInput) * Smooth(.28, .91, Throttle);
            double rate = 1.65 - (_quad ? 2.46 : 2.52) * pull + 1.5 * Max(Brake, Drift) + 1.8 * Max(0, PitchInput);
            double rider = Clamp((rate - local.X) * 9 - (double)Moment.Dot(basis.X) / inertia.X * .92, -24, 24);
            Moment += axis * (float)(rider * (1 - over) + over * (Max(Brake, Drift) * 9 - 4));
            if (Fronts == 0 && incline > .224 && rear.force > 0) stunt = "Wheelie";
        }
        double target = 0;
        if (canLift && _speed > .55 && Fronts > 0 && Brake > .32 && PitchInput > .26)
        {
            double effort = Smooth(.26, .98, PitchInput) * Smooth(.32, .93, Brake);
            target = -(_quad ? .425 : .55) * effort * Smooth(.7, 4.6, _speed);
        }
        if (Abs(target) > .02 || Abs(Stoppie) > .01)
        {
            Stoppie = Mathf.MoveToward(Stoppie, target, _dt * 1.72);
            double command = Clamp((incline - Stoppie) * 54 - local.X * 10.5, -10.5, 10.5);
            double correction = command - (double)Moment.Dot(basis.X) / inertia.X;
            Moment += axis * (float)Clamp(correction, -27, 27);
            if (Fronts == Contacts && incline < -.25) stunt = "Stoppie";
        }
        AirHold = default;
        Carve = 0;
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
            double distance = center.Y - sand.Height(center.X, center.Z);
            if (distance * sand.Normal(center.X, center.Z).Y < w.radius + .025) return false;
        }
        return supported;
    }
}
