using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    private static readonly double[] DrivenGrip = [.125, .18, .3, .153, .251, .24];
    private static readonly double[] BrakeStrength = [1, 1, 1.97, .76, 2.88, 8.76];
    private readonly record struct Turn(double Pace, double Press, double Rack,
        double Oversteer, double Slide, double Walking, double Buried, double Breakout,
        double Kick, double RearWeight, double GroundSpeed, bool Lever);
    private readonly record struct Suspension(double Load, double Touchdown, bool Grounded, bool Flying, double Air);
    private Turn _turn;
    private Suspension _leg;
    private int _tread;
    private double _paddle, _powder;
    public double Excavation { get; private set; }
    public double SideForce { get; private set; }
    public double Resistance { get; private set; }
    public double Shear { get; private set; }
    public double Wall { get; private set; }
    public double Bend { get; private set; }

    public void Chassis(int tread, double paddle, double load, double touchdown, bool grounded, bool flying, double air)
    {
        Excavation = 0;
        _tread = tread;
        _paddle = paddle;
        _leg = new(load, touchdown, grounded, flying, air);
    }

    // The sand and the spring yield in series. This is the deformation of
    // the contact bed alone. The shock only takes the remaining movement.
    public double Sink(Tire w, double gap, double approach, double cohesion, double cut, bool driven)
    {
        double previous = w.sink, width = w.width, area = w.area, radius = w.radius, loose = w.loose;
        double speed = w.speed, caught = w.caught;
        double stress = Max(0, w.spring * (w.sag - gap - previous) / _leg.Load - approach * .073);
        stress *= .21 / (width * area) * Sqrt(.33 / radius) * (_leg.Load / 890);
        double spin = Abs(speed * radius - _speed);
        double pace = Abs(_speed);
        double flotation = 1 - .61 * Smooth(2, 20, pace);
        if (_tread == 1 && driven) flotation *= .78;
        else if (_tread == 2) flotation *= 1.16;
        double depth = (.012 + .065 * loose) * Sqrt(Min(2.5 / Sqrt(area), stress));
        depth *= flotation + .38 * Smooth(1, 12, spin);
        double give = loose * loose * (1 - cohesion) * flotation;
        depth *= (1 + .31 * give) * (1 - .22 * cohesion);
        _powder = Smooth(.67, .97, loose) * (1 - cohesion) * (1 - Smooth(4, 14, pace));
        depth += .029 * _powder * Smooth(.32, 1.5, stress) * Smooth(.4, 4.8, spin);
        double fill = Smooth(.048, .13, cut) * (1 - Smooth(6, 18, pace));
        depth += fill * give * Smooth(.16, 1.14, stress) * .048;
        depth += caught * (.032 + .058 * loose);
        depth += .063 * loose * Smooth(2, 9, -approach);
        depth = Min(depth, Min(radius * .39, Max(0, w.sag - gap)));
        double rate = depth > previous ? 13 + 6 * give : 8 - 3 * give;
        rate += Min(21, Abs(approach) * 4 + pace * .67);
        return Mix(previous, depth, 1 - Exp(-rate * _dt));
    }

    // Lean is how much further this wheel is up than the other on its axle.
    public double Load(Tire w, double normalSpeed, double sinkRate, double gap, double lean, bool wasDown)
    {
        double closing = normalSpeed + Clamp(sinkRate, -.46, .94) * .64;
        double progressive = 1 + .116 * Max(0, -normalSpeed - 2);
        // The crater a landing digs keeps most of the energy.
        if (closing > 0 && _leg.Touchdown > 0)
            progressive += .9 * w.loose * Smooth(0, .20, _leg.Touchdown);
        Bend = w.bend;
        if (_wear)
        {
            if (gap < -w.travel && normalSpeed < -7)
                Bend = Min(1, w.bend + Smooth(7, 17, -normalSpeed) * _dt * 6);
            progressive *= (1 - .43 * Bend) * (w.failure ? .42 : 1);
        }
        // Spring and damper firm up as they near full bump. The bar moves load
        // from the inside wheel to the outside one and adds none of its own.
        double deep = Max(0, w.compression) / w.travel;
        double firm = 1 + w.ramp * deep * deep;
        double spring = w.spring * (w.sag + w.compression * firm) * (1 - .31 * Bend) + w.bar * lean;
        double load = Clamp(spring - closing * progressive * (closing < 0 ? w.bump * firm : w.rebound), 0, _leg.Load * 25);
        if (_leg.Grounded && wasDown && _turn.GroundSpeed > 10 && !_leg.Flying && _leg.Touchdown <= 0 && !_turn.Lever)
        {
            double limit = w.force + _leg.Load * (_quad ? 1.5 : 1.13);
            if (load > limit) load = Mix(load, limit, .85 * _turn.Rack * Smooth(10, 24, _turn.GroundSpeed));
        }
        return load;
    }

    private readonly record struct Patch(bool Driven, double Loose, double Depth, double Slip,
        double Along, double Side, double Area, double Plow, double Load, double Cohesion, double Flow, double Mud)
    {
        public double Trench => Smooth(.004, .135, Depth);
    }

    // What the ground gives sideways. Firm ground holds hard and lets go at a
    // small slip angle. Sand gives a little at once and more all the way round.
    // Knee and Yield are the tangents of the slip angles where each is spent.
    // Plow is the push of a sidewall buried one wheel radius deep. Sand weighs
    // on sand, so it grows with the square of the depth.
    // Angle is the drift the rider starts to catch, Swing how fast the bars
    // may turn the body against its own path. Settle is how firmly the rider
    // steadies the tail on firm ground and Float how little they can on sand.
    private readonly record struct Hold(double Firm, double Sand, double Plow, double Knee,
        double Yield, double Angle, double Swing, double Settle, double Float);
    private static readonly Hold[] Holds =
    [
        new(1.26, 1.06, 17, .12, .42, .38, .95, 5.5, 4.6),
        new(1.24, 1.04, 12, .13, .45, .40, 1.05, 5.4, 4.6),
        new(1.30, 1.02, 18, .13, .45, .44, .85, 4.3, 3.4),
        new(1.26, 1.12, 12, .13, .44, .40, .95, 4.7, 5),
        new(1.28, 1.00, 18, .13, .46, .44, .85, 4.3, 3.3),
        new(1.26, 1.00, 17, .14, .47, .42, .95, 4.2, 3.3)
    ];

    // Mud is a film of slurry over a sticky body. Film is the friction of a
    // clogged tread, Lug what it gains once it turns fast enough to throw the
    // clay out, Side its grip across the film and Suck the pull on a tire that
    // barely moves. Speed carries a machine through that pull.
    private readonly record struct Mire(double Film, double Lug, double Side, double Suck);
    private static readonly Mire[] Mires =
    [
        new(.30, .46, .38, .08), new(.29, .48, .34, .10), new(.28, .52, .33, .08),
        new(.30, .48, .35, .09), new(.29, .54, .33, .10), new(.29, .58, .33, .11)
    ];

    // One pass packs the floor of a rut. It then carries more weight, but the
    // grains still shear, so a machine cannot lean on the track it is cutting.
    private static double Shearing(double loose, double packed) =>
        Smooth(.10, .48, loose / (1 - .82 * packed) * (1 - .35 * packed));

    // At a walk the front pushes a wedge ahead of it before the sand resists.
    private double Knee(double flow, bool driven)
    {
        ref readonly var hold = ref Holds[_kind];
        double push = driven ? 0 : .45 * (1 - Smooth(3, 13, Abs(_speed)));
        return Mix(hold.Knee, hold.Yield * (1 + push), flow);
    }

    private (double Mu, double Bite, double SideGrip) Material(in Patch p, double cover, double salt,
        double density, double normalY, double wear)
    {
        double mu = 1.285 - p.Loose * .225 - p.Trench * .12;
        if (p.Driven) mu += DrivenGrip[_kind] * Smooth(.1, .9, _throttle);
        double bite = .71 - .39 * p.Loose;
        double across = Smooth(.15, 3, Abs(p.Side));
        Resistance = .035 + .049 * p.Loose + .45 * p.Plow + (.011 + .023 * across) * p.Trench;
        Resistance += p.Loose * .048 * Smooth(.42, 3, Abs(p.Side));
        // A fast tire rides higher but throws the sand it parts, so letting
        // off in the dunes slows a machine at any speed.
        Resistance += p.Flow * (.03 + .04 * Smooth(3, 24, Abs(p.Along)));
        double lateral = Mix(Holds[_kind].Firm, Holds[_kind].Sand, p.Flow);
        double bridge = p.Cohesion * (1 - .74 * Smooth(.7, 7, Abs(p.Slip) + Abs(p.Side)));
        mu += .11 * bridge;
        bite += .14 * bridge;
        lateral += .15 * bridge;

        // A racing line carries thrust along the rut. Sliding across it or
        // spinning the tread rapidly reopens the packed surface.
        double line = cover * (1 - Smooth(.4, .9, _climb)) * Smooth(.70, .99, density);
        line *= Smooth(.03, .09, p.Depth) * (1 - across) * (1 - Smooth(1, 9, Abs(p.Slip)));
        if (p.Driven) line *= 1 - Max(_drift, _turn.Slide);
        double scour = cover * Smooth(.70, .96, p.Loose) * (1 - p.Cohesion) * Smooth(.08, .16, 1 - normalY);
        bite += .085 * line + .055 * salt - .048 * scour;
        mu += .07 * line + .035 * salt - .042 * scour;
        Resistance *= 1 - .17 * line - .20 * salt + .15 * scour;
        Shear = 1;
        if (_wear)
        {
            mu *= 1 - .19 * wear;
            lateral *= 1 - .28 * wear;
        }
        if (p.Driven)
        {
            bite *= 1 - .22 * _turn.Kick - .092 * _powder * Smooth(2, 14, Abs(p.Slip));
            Shear += .27 * _turn.Kick;
        }
        if (_tread == 1 && p.Driven)
        {
            mu += .06 + .27 * p.Loose * _paddle + .085 * p.Trench;
            bite = .81 * Sqrt(_paddle);
            Shear = 1.44 * _paddle;
            Resistance += .019 * _paddle * _paddle;
            lateral *= .79;
        }
        else if (_tread == 1) lateral *= 1.10;
        else if (_tread == 2)
        {
            mu -= .046 + .17 * p.Loose + .078 * p.Trench;
            bite *= .83;
            Resistance *= .72 + p.Loose * .42;
            lateral *= 1.16;
            Shear = .81;
        }
        Resistance += (p.Area - 1) * (.042 - .083 * p.Loose);
        bite *= 1 + (p.Area - 1) * p.Loose * .54;
        mu += (p.Area - 1) * p.Loose * .21;
        if (p.Mud > 0)
        {
            ref readonly var mire = ref Mires[_kind];
            // Narrow grooves of a hardpack tire clog first.
            double tread = _tread == 2 ? .8 : _tread == 1 && p.Driven ? 1.12 : 1;
            double clear = Smooth(3, 11, Abs(p.Slip + p.Along));
            mu = Mix(mu, tread * (mire.Film + mire.Lug * clear), p.Mud);
            lateral = Mix(lateral, tread * mire.Side, p.Mud);
            Resistance = Mix(Resistance, .05 + (.42 * p.Plow + mire.Suck) * (1 - .8 * Smooth(1, 10, Abs(p.Along))), p.Mud);
        }
        return (mu, bite, lateral);
    }

    private void Driven(in Patch p, ref double mu, ref double bite)
    {
        double kneading = Smooth(3, 18, Abs(p.Slip)) * (1 - Smooth(.25, 1.8, Abs(_speed)));
        double hole = Smooth(.085, .23, p.Depth) * Max(Smooth(.22, .54, p.Depth), Smooth(.18, .68, p.Loose));
        Excavation = Max(Excavation, kneading * hole / Sqrt(p.Area));
        mu *= 1 - .84 * _turn.Buried;
        if (p.Slip > 0 && !_digging && (_spinup > 0 || _climb > 0 || _frontHold > 0))
        {
            double sustained = _climb * (1 - _turn.Walking) * Clamp(1 - .22 / bite, 0, .74);
            double churn = Max(_spinup * (.47 + .43 * p.Loose), sustained);
            churn *= Smooth(.3, 2, p.Slip) * (.24 + .76 * Smooth(.065, .27, p.Loose));
            churn *= _tread == 1 ? .75 : 1 / Sqrt(p.Area);
            bite *= 1 - Min(.76, churn);
            mu = Mix(mu * (1 - .12 * churn), .24, _frontHold);
        }
        if (_digging) mu = .16;
        else if (_turn.Breakout > .7) mu = Min(mu, .85);
    }

    // Share of the side grip used at a slip of so many knees, and the reverse.
    // Firm ground turns a sharp corner there. Sand bends over slowly.
    private static double Curve(double flow) => Mix(2.4, 1.3, flow);
    private static double Grip(double knees, double bend) => knees / Pow(1 + Pow(knees, bend), 1 / bend);
    private static double Spend(double share, double bend) => share / Pow(1 - Pow(share, bend), 1 / bend);

    // Sliding friction points against the sliding. While a tread bites, side
    // force follows the slip angle. Once it spins, the sideways part is only
    // the sideways share of its motion over the ground, which is what lets a
    // rear axle step out under power and tuck back in when the throttle shuts.
    private double Sideways(in Patch p, double along, double mu, double bite)
    {
        double knee = Knee(p.Flow, p.Driven);
        double across = Abs(p.Side) / (Max(2, Abs(along)) * knee);
        // Firm ground lets go for good once the tire slides across it.
        double hold = Grip(across, Curve(p.Flow)) * (1 - .24 * (1 - p.Flow) * Smooth(2, 7, across));
        if (!p.Driven) return hold;
        double spin = p.Slip > 0 ? 1 : _drift;
        double drive = Abs(p.Slip) * bite / Max(.1, mu);
        double total = Sqrt(drive * drive + across * across);
        double share = Abs(p.Side) / Max(.01, Sqrt(p.Side * p.Side + p.Slip * p.Slip));
        double sliding = Min(hold, Max(.3 - .1 * p.Mud, share * Min(1, total)));
        return Mix(hold, sliding, spin * Smooth(.8, 3.6, total)) * (1 - .42 * _drift);
    }

    private double Support(in Patch p)
    {
        double grip = p.Load;
        if (_turn.GroundSpeed > 12 && grip > _leg.Load * 1.65)
        {
            double impact = _turn.Rack * Smooth(12, 26, _turn.GroundSpeed) * Smooth(.2, 3, Abs(p.Side));
            grip -= (grip - _leg.Load * 1.65) * impact * (p.Driven ? .72 : .42) * (1 - .94 * _drift);
        }
        if (!p.Driven && _turn.GroundSpeed > 10 && !_turn.Lever)
        {
            double single = _turn.Rack * (1 - Smooth(.04, .55, _turn.RearWeight / _leg.Load));
            grip = Mix(grip, Min(grip, _leg.Load * 1.25), _quad ? single * .34 : single);
        }
        return grip;
    }

    public Vector2 Traction(bool driven, Vector4 layers, double depth, double slip, double side, double along,
        double area, double plow, double load, double cohesion, double flow, double mud, double cover, double salt, Vector3 plane,
        double treadLoss, double edge, double previousSide, double caught, double berm, Vector3 forward, double engine)
    {
        var p = new Patch(driven, layers.X, depth, slip, along, side, area, plow, load, cohesion, flow, mud);
        var (mu, bite, grip) = Material(p, cover, salt, layers.W, plane.Y, treadLoss);
        if (driven) Driven(p, ref mu, ref bite);
        double support = Support(p);
        double budget = support * mu, sideBudget = support * grip;
        double used = Sideways(p, along, mu, bite);
        double lateral = -Sign(side) * used * sideBudget;

        // A buried sidewall shoves sand ahead of it and leans on any bank it
        // has thrown up. A loose rut wall falls away instead of steering.
        double angle = Abs(side) / Max(2, Abs(along));
        double broad = Abs(side) / Sqrt(side * side + along * along + .25);
        double buried = plow * broad;
        double shove = support * Holds[_kind].Plow * buried * buried * (1 - .55 * mud);
        shove += support * .38 * berm * Smooth(.05, .4, angle);
        if (driven) shove *= 1 - .4 * Smooth(2, 10, Abs(slip));
        lateral += Clamp(edge, -.37, .37) * load * .58 * p.Trench * (1 - .9 * p.Flow);
        double delay = .012 + p.Loose * (driven ? .022 : .017);
        SideForce = Mix(previousSide, lateral - Sign(side) * shove, 1 - Exp(-_dt / delay));

        // A tire dragged nearly broadside digs in and pushes from its foot,
        // which can trip the machine. One that still rolls climbs out of its
        // own furrow, and firm ground offers little to dig into.
        Wall = caught * Smooth(.4, 3, Abs(side)) * (.4 + .6 * p.Flow) * (1 - .6 * mud);
        float y = (float)Clamp(SideForce, -sideBudget - shove, sideBudget + shove);
        float x = (float)(slip * _leg.Load * bite);
        double spare = budget * Sqrt(Max(0, 1 - .85 * used * used));
        if (driven && slip > 0 && _climb > 0 && _pitch > -.27)
        {
            double yield = load * (1.32 - .59 * Smooth(.12, .25, forward.Dot(plane)));
            spare = Min(spare + .12 * _climb * load, Mix(budget, yield, Smooth(0, .48, _climb)));
        }
        if (driven && slip > 0 && !_digging && _throttle > .5 && _turn.Breakout <= .7)
        {
            double heel = Smooth(.5, 2.5, slip) * (1 - Smooth(8, 18, slip));
            heel *= 1 - Smooth(1.5, 5, Abs(side));
            heel *= (1 - _drift) * (1 - _frontHold) * (1 - .4 * mud);
            heel *= 1 - Smooth(.14, .34, Abs(forward.Y));
            heel *= 1 - Smooth(0, .2, Abs(_pitch));
            double thrust = Smooth(8, 20, engine / (_mass / (_quad ? 2 : 1)));
            spare += load * (.115 + .183 * thrust + .072 * p.Loose) * heel;
            x = (float)(x * (1 + _climb * .39));
        }
        x = (float)Clamp(x, -spare, spare);
        if ((_leg.Flying && _leg.Air > .32) || _leg.Touchdown > 0)
        {
            double settling = _leg.Flying ? 1 : Smooth(0, .24, _leg.Touchdown);
            double scrub = settling * Smooth(2, 12, Abs(side)) * (.47 + .53 * p.Loose);
            double limit = Min(load, _leg.Load * (1.25 + .5 * cohesion)) * (2.06 - .71 * scrub);
            y = (float)Mix(y, Clamp(y, -limit, limit), scrub * .52);
        }
        return new Vector2(x, y);
    }

    private double Flywheel(bool front) => front && !_quad ? .85 : WheelInertia;

    public double WheelSpeed(double speed, double torque, double push, double radius, bool driven, double brake)
    {
        double inertia = Flywheel(!driven);
        speed = Clamp(speed + (torque - push * radius) * _dt / inertia, -46, 75 / radius);
        double rearBrake = _drift * 580 * (1 - .81 * _turn.Slide);
        double braking = driven ? brake * 340 * (1 - _frontHold) + rearBrake : brake * 480;
        braking *= BrakeStrength[_kind];
        if (_digging && driven) braking = 0;
        return Mathf.MoveToward(speed, 0, _dt * (braking + (Abs(_throttle) > .1 ? .36 : 1.6)) / inertia);
    }
}
