using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    private static readonly double[] DrivenGrip = [.125, .18, .3, .153, .251, .24];
    private static readonly double[] BrakeStrength = [1, 1, 1.97, .76, 2.88, 8.76];
    private readonly record struct Turn(double Pace, double Press, double Rack,
        double Oversteer, double Slide, double Walking, double Kick,
        double RearWeight, double GroundSpeed, bool Lever);
    private Turn _turn;
    // The weight each wheel carries at rest on level ground, all alike.
    private double _rest;
    private int _tread;
    private double _paddle, _powder;
    public double Excavation { get; private set; }
    // What friction can hold along the tread in this tick.
    public double Budget { get; private set; }
    public double SideForce { get; private set; }
    public double Resistance { get; private set; }
    public double Shear { get; private set; }
    public double Wall { get; private set; }
    public double Bend { get; private set; }
    public double Strut { get; private set; }
    public double Float { get; private set; }

    public void Chassis(int tread, double paddle, double load)
    {
        Excavation = 0;
        _tread = tread;
        _paddle = paddle;
        _rest = load;
    }

    // The sand yields under the load the tire really puts on it. Reach is how
    // far the tire overlaps the undisturbed bed.
    public double Sink(Tire w, double reach, double approach, double cohesion, double mud, double bottom, bool driven)
    {
        double previous = w.sink, width = w.width, area = w.area, radius = w.radius, loose = w.loose;
        double speed = w.speed, caught = w.caught;
        double stress = Max(0, w.force / _rest - approach * .073);
        stress *= .21 / (width * area) * Sqrt(.33 / radius) * (_rest / 890);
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
        depth += caught * (.032 + .058 * loose) * (1 - mud);
        depth += .063 * loose * Smooth(2, 9, -approach);
        double slow = mud * (1 - Smooth(2, 12, pace));
        depth = Min(depth * (1 + .25 * slow), Min(radius * (.39 + .08 * slow), Max(0, reach)));
        double rate = depth > previous ? 13 + 6 * give : 8 - 3 * give;
        rate += Min(21, Abs(approach) * 4 + pace * .67);
        double sink = Mix(previous, depth, 1 - Exp(-rate * _dt));
        if (mud > 0)
        {
            // Mud goes on creeping from under a wheel that stands, faster where it is
            // stirred, and lets it up again only as it rolls out of its own hole.
            double most = Max(depth, Min(radius * Swallow, bottom));
            double last = Mix(depth, most, Min(1, w.force / _rest) / (1 + 2 * pace));
            double creep = Mix(previous, last, 1 - Exp(-(previous < last ? .8 + .1 * spin : pace / radius) * _dt));
            sink = Mix(sink, previous < depth ? Max(sink, creep) : creep, mud);
        }
        return Clamp(sink, 0, Max(0, reach));
    }

    // How much lower its load holds the axle than the weight at rest does.
    public double Squash(Tire w)
    {
        double flat = Hubs[_kind].Flat * w.area, rim = w.radius * Rim;
        double squash = flat * w.force / (w.spring * w.sag);
        return Min(squash, rim) + Max(0, squash - rim) / (1 + Crush) - flat;
    }

    // Past this share of its radius a tire is crushed against the rim.
    private const double Rim = .3, Crush = 4;
    // Loose sand bears this many times the weight at rest before it yields,
    // and takes up this share of whatever comes on top.
    private const double Bearing = 1.4, Yield = .85;
    // Neither a slack tire nor a bump rubber returns all of a hard hit. Folded
    // is the share a sidewall keeps of what goes beyond twice the weight at
    // rest, Buffer what is left of the push of the rubber as the leg opens.
    private const double Folded = .7, Buffer = .3;

    // The wheel hangs between two springs, its leg and its own tire, so it is
    // solved in small steps with the body carried along. Lean is how much further
    // it is up than the other wheel on its axle, up how upright it meets the ground.
    // Water pushes on the same wheel, so the leg feels it as it feels the ground,
    // and rising is how fast the body leaves it. Returns the mean push of the
    // ground and leaves those of the leg and the water in Strut and Float.
    private double Carry(Tire w, double reach, double leaving, double up, double lean, double cling, in WaterPush water, double rising)
    {
        const int Steps = 4;
        ref readonly var hub = ref Hubs[_kind];
        double weight = w.spring * w.sag, mass = weight / Gravity;
        double flat = hub.Flat * w.area, rubber = weight / flat, rim = w.radius * Rim;
        // Springs are rated for the whole weight, so the leg of a machine whose
        // wheels weigh something carries a little less than its spring says.
        double carried = (1 - hub.Mass / mass) / hub.Mass, give = carried + 1 / mass;
        double yielding = 2 * .4 * Sqrt(rubber * hub.Mass);
        double step = _dt / Steps, ground = 0, load = 0;
        double wash = step * water.Damping / hub.Mass;
        rising -= leaving / up;
        double x = w.compression, rate = w.hop;
        Bend = w.bend;
        double tired = _wear ? (1 - .43 * Bend) * (w.failure ? .42 : 1) : 1;
        Strut = Float = 0;
        for (int i = 0; i < Steps; i++)
        {
            double squash = reach - x;
            // Rubber springs back. What is crushed against the rim hardly does.
            double opening = leaving / up + rate;
            double crush = Crush * Max(0, squash - rim) * (opening > 0 ? .15 : 1);
            // Loose sand packs down under more than it can carry and stays
            // packed, so a tire that comes up again is not thrown.
            double pack = Mix(w.loose * Yield * Max(0, squash - Bearing * flat),
                Max(w.loose * Max(0, squash - flat), Folded * Max(0, squash - 2 * flat)), Clamp(opening * 3, 0, 1));
            // Mud holds on to a tire that is pulled out of it.
            double pull = cling * weight * Clamp(opening * 4, 0, 1);
            ground = squash > 0 ? Max(-pull, rubber * (squash - pack + crush) - yielding * opening) : -pull;
            // Spring and damper firm up near full bump. The bar moves load from the
            // inside wheel to the outside one and adds none of its own.
            double deep = Max(0, x) / w.travel;
            double firm = 1 + w.ramp * deep * deep;
            double leg = w.spring * (w.sag + x * firm) * (1 - .31 * Bend) + w.bar * lean;
            leg += weight * 100 * Pow(Max(0, deep - .7), 2) * Mix(1, Buffer, Clamp(-rate * 3, 0, 1));
            leg += rate * tired * firm * (rate > 0 ? w.bump : w.rebound);
            rate += step * (ground * up / hub.Mass - leg * give);
            if (water.Lift > 0)
            {
                double body = leaving / up + rising;
                double afloat = (rate + step * water.Lift / hub.Mass - wash * body) / (1 + wash);
                double lift = water.Lift - water.Damping * (body + afloat);
                // A tire that jumps out of the water is not held back by it.
                if (lift > 0)
                {
                    rate = afloat;
                    Float += lift / Steps;
                }
            }
            double end = Clamp(x + rate * step, -w.sag, w.travel);
            if (end != x + rate * step)
            {
                // At either stop the wheel and the body go on as one.
                leg += rate / (give * step);
                rate = 0;
            }
            x = end;
            leaving += step * (leg / mass - Gravity * Orientation.Y.Y);
            reach -= step * leaving / up;
            Strut += leg / Steps;
            load += ground / Steps;
            if (_wear && squash > rim)
                Bend = Min(1, Bend + Smooth(7, 17, -leaving) * step * 6);
        }
        w.compression = x;
        w.hop = rate;
        return Clamp(load, 0, _rest * 25);
    }

    private readonly record struct Patch(bool Driven, double Loose, double Depth, double Slip,
        double Along, double Side, double Area, double Plow, double Load, double Cohesion, double Flow, double Mud, double Hold)
    {
        public double Trench => Smooth(.004, .135, Depth);
    }

    // What the ground gives sideways. Firm ground holds hard and lets go at a
    // small slip angle. Sand gives a little at once and more all the way round.
    // Knee and Yield are the tangents of the slip angles where each is spent.
    // Plow is the push of a sidewall buried one wheel radius deep. Sand weighs
    // on sand, so it grows with the square of the depth.
    // Share is how much of that force the rider asks of the front, and Swing how
    // fast hips, pegs and throttle turn the body against its own path. Settle is
    // how firmly the rider steadies the tail on firm ground and Float how little
    // they can on sand.
    private readonly record struct Hold(double Firm, double Sand, double Plow, double Knee,
        double Yield, double Share, double Swing, double Settle, double Float);
    private static readonly Hold[] Holds =
    [
        new(1.26, 1.06, 5, .12, .25, .64, .66, 5.5, 4.6),
        new(1.24, 1.04, 5, .13, .27, .70, 1.85, 5.4, 4.6),
        new(1.30, 1.02, 12.5, .13, .27, .70, 1.2, 4.3, 3.4),
        new(1.26, 1.05, 5, .13, .265, .70, 2.1, 4.7, 5),
        new(1.28, 1.00, 12.5, .13, .275, .70, 1.2, 4.3, 3.3),
        new(1.26, 1.00, 12, .14, .28, .70, 1.3, 4.2, 3.3)
    ];

    // One pass packs the floor of a rut. It then carries more weight, but the
    // grains still shear, so a machine cannot lean on the track it is cutting.
    private static double Shearing(double loose, double packed) =>
        Smooth(.10, .48, loose / (1 - .82 * packed) * (1 - .35 * packed));

    // Bars turned while the front brake holds against the engine, to swing the
    // tail round the nose.
    private double Pivot => _frontHold * _turn.Press;

    private double Knee(double flow) => Mix(Holds[_kind].Knee, Holds[_kind].Yield, flow);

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
            // Narrow grooves of a hardpack tire clog first.
            double tread = _tread == 2 ? .8 : _tread == 1 && p.Driven ? 1.12 : 1;
            mu = Mix(mu, tread * p.Hold, p.Mud);
            lateral = Mix(lateral, tread * Film, p.Mud);
            Resistance = Mix(Resistance, .04, p.Mud);
        }
        return (mu, bite, lateral);
    }

    private void Driven(in Patch p, ref double mu, ref double bite)
    {
        double kneading = Smooth(3, 18, Abs(p.Slip)) * (1 - Smooth(.25, 1.8, Abs(_speed)));
        double hole = Smooth(.085, .23, p.Depth) * Max(Smooth(.22, .54, p.Depth), Smooth(.18, .68, p.Loose));
        Excavation = Max(Excavation, kneading * hole / Sqrt(p.Area));
        if (p.Slip > 0 && (_spinup > 0 || _climb > 0 || _frontHold > 0))
        {
            double sustained = _climb * (1 - _turn.Walking) * Clamp(1 - .22 / bite, 0, .74);
            double churn = Max(_spinup * (.47 + .43 * p.Loose), sustained);
            churn *= Smooth(.3, 2, p.Slip) * (.24 + .76 * Smooth(.065, .27, p.Loose));
            churn *= _tread == 1 ? .75 : 1 / Sqrt(p.Area);
            bite *= 1 - Min(.76, churn);
            mu *= 1 - .12 * churn;
        }
        // A tread that turns without getting anywhere shovels its own footing
        // away. In a hole the walls run back in under it, so only a slow wheel
        // finds hold there.
        double still = Smooth(.7, .97, Abs(p.Slip) / (Abs(p.Slip) + _turn.GroundSpeed + .3));
        double fill = Smooth(.16, .66, p.Depth);
        mu *= 1 - .8 * still * fill * Smooth(3, 12, Abs(p.Slip)) * (1 - p.Mud);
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
        double knee = Knee(p.Flow);
        double least = p.Driven ? 2 : 2 - 1.2 * Pivot;
        double across = Abs(p.Side) / (Max(least, Abs(along)) * knee);
        // Firm ground lets go for good once the tire slides across it.
        double hold = Grip(across, Curve(p.Flow)) * (1 - .24 * (1 - p.Flow) * Smooth(2, 7, across));
        if (!p.Driven) return hold;
        double spin = p.Slip > 0 ? 1 : _drift;
        double drive = Abs(p.Slip) * bite / Max(.1, mu);
        double total = Sqrt(drive * drive + across * across);
        // Knobs keep some hold across their spin, so the further the tail swings
        // out the harder it is to push on.
        double share = Pow(Abs(p.Side) / Max(.01, Sqrt(p.Side * p.Side + p.Slip * p.Slip)), .5 + .5 * Pivot);
        // A spinning tread keeps cutting an edge into fresh sand to lean on.
        // Swept round a braked nose it finds none and has only friction.
        double edge = (.2 - .07 * p.Mud) * (1 - Pivot);
        double sliding = Min(hold, Max(edge, share * Min(1, total)));
        return Mix(hold, sliding, spin * Smooth(.8, 3.6, total)) * (1 - .5 * _drift);
    }

    // A blow crushes the ground and the tire. Neither holds or drags any
    // harder in proportion, so a landing keeps most of its speed.
    private double Purchase(double load) => load - .7 * Max(0, load - 2 * _rest);

    private double Support(in Patch p)
    {
        double grip = Purchase(p.Load);
        if (!p.Driven && _turn.GroundSpeed > 10 && !_turn.Lever)
        {
            double single = _turn.Rack * (1 - Smooth(.04, .55, _turn.RearWeight / _rest));
            grip = Mix(grip, Min(grip, _rest * 1.25), _quad ? single * .34 : single);
        }
        return grip;
    }

    public Vector2 Traction(bool driven, Vector4 layers, double depth, double slip, double side, double along,
        double area, double plow, double load, double cohesion, double flow, double mud, double hold, double cover, double salt, Vector3 plane,
        double treadLoss, double edge, double previousSide, double caught, double berm, Vector3 forward, double engine)
    {
        var p = new Patch(driven, layers.X, depth, slip, along, side, area, plow, load, cohesion, flow, mud, hold);
        var (mu, bite, grip) = Material(p, cover, salt, layers.W, plane.Y, treadLoss);
        if (driven) Driven(p, ref mu, ref bite);
        double support = Support(p);
        double budget = Budget = support * mu, sideBudget = support * grip;
        // A turned front tire driven against its brake leans on its wedge as well.
        if (!driven) sideBudget *= 1 + 1.4 * Pivot * Brake;
        double used = Sideways(p, along, mu, bite);
        double lateral = -Sign(side) * used * sideBudget;

        // A buried sidewall shoves sand ahead of it along the length that faces
        // the slide and leans on any bank it has thrown up. A tread that spins
        // digs most of that wedge away.
        double angle = Abs(side) / Max(2, Abs(along));
        double facing = Abs(side) / Sqrt(side * side + along * along + .25);
        double shove = support * Holds[_kind].Plow * plow * plow * facing * (1 - mud);
        shove += support * .38 * berm * Smooth(.05, .4, angle);
        if (driven) shove *= 1 - (.6 + .4 * Pivot) * (1 - Abs(side) / Sqrt(side * side + slip * slip + .01)) * Smooth(1, 6, Abs(slip));
        lateral += Clamp(edge, -.37, .37) * load * .58 * p.Trench * (1 - .9 * p.Flow);
        double delay = .012 + p.Loose * (driven ? .022 : .017);
        SideForce = Mix(previousSide, lateral - Sign(side) * shove, 1 - Exp(-_dt / delay));

        // A tire dragged nearly broadside digs in and pushes from its foot,
        // which can trip the machine. One that still rolls climbs out of its
        // own furrow, and firm ground offers little to dig into.
        Wall = caught * Smooth(1.25, 12, Abs(side)) * (.4 + .6 * p.Flow) * (1 - .6 * mud);
        float y = (float)Clamp(SideForce, -sideBudget - shove, sideBudget + shove);
        float x = (float)(slip * _rest * bite);
        double spare = budget * Sqrt(Max(0, 1 - .85 * used * used));
        if (driven && slip > 0 && _climb > 0 && _pitch > -.27)
        {
            double yield = load * (1.32 - .59 * Smooth(.12, .25, forward.Dot(plane)));
            spare = Min(spare + .12 * _climb * load, Mix(budget, yield, Smooth(0, .48, _climb)));
        }
        if (driven && slip > 0 && _throttle > .5)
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
        return new Vector2(x, y);
    }

    private double Flywheel(bool front) => front && !_quad ? .85 : WheelInertia;

    public double WheelSpeed(double speed, double torque, double push, double radius, bool driven, double brake)
    {
        double inertia = Flywheel(!driven);
        speed = Clamp(speed + (torque - push * radius) * _dt / inertia, -46, 75 / radius);
        double rearBrake = _drift * 580 * (1 - .81 * _turn.Slide);
        // To swing the tail round, a rider lets the front roll along its arc
        // and squeezes harder as the machine starts to run away.
        double ease = 1 - Pivot * (.96 - .576 * Smooth(4, 8, _turn.GroundSpeed));
        double braking = driven ? brake * 340 * (1 - _frontHold) + rearBrake : brake * 480 * ease;
        braking *= BrakeStrength[_kind];
        return Mathf.MoveToward(speed, 0, _dt * (braking + (Abs(_throttle) > .1 ? .36 : 1.6)) / inertia);
    }
}
