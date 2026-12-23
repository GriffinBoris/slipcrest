using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    private static readonly double[] DrivenGrip = [.125, .18, .3, .153, .251, .24];
    private static readonly double[] BrakeStrength = [1, 1, 1.97, .76, 2.88, 8.76];
    private readonly record struct Turn(double Pace, double Press, double TurnIn, double Rack,
        double Oversteer, double Slide, double Walking, double Buried, double Breakout,
        double Kick, double Wheelbase, double RearWeight, double GroundSpeed, bool Lever);
    private readonly record struct Suspension(double Load, double Sag, double Travel, double Spring,
        double Damper, double Bump, double Rebound, double Touchdown, bool Grounded, bool Flying, double Air);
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

    public void Chassis(int tread, double paddle, double load, double sag, double travel, double spring,
        double damper, double bump, double rebound, double touchdown, bool grounded, bool flying, double air)
    {
        Excavation = 0;
        _tread = tread;
        _paddle = paddle;
        _leg = new(load, sag, travel, spring, damper, bump, rebound, touchdown, grounded, flying, air);
    }

    // The sand and the spring yield in series. This is the deformation of
    // the contact bed alone. The shock only takes the remaining movement.
    public double Sink(double previous, double gap, double width, double area, double radius, double approach,
        double loose, double cohesion, double speed, double cut, double caught, bool driven)
    {
        double stress = Max(0, (_leg.Sag - gap - previous) / _leg.Sag - approach * .073);
        stress *= .21 / (width * area) * Sqrt(.33 / radius) * (_leg.Load / 890);
        double spin = Abs(speed * radius - _speed);
        double pace = Abs(_speed);
        double flotation = 1 - .61 * Smooth(2, 20, pace);
        if (_tread == 1 && driven) flotation *= .78;
        else if (_tread == 2) flotation *= 1.16;
        double depth = (.012 + .065 * loose) * Sqrt(Min(2.5, stress));
        depth *= flotation + .38 * Smooth(1, 12, spin);
        double give = loose * loose * (1 - cohesion) * flotation;
        depth *= (1 + .31 * give) * (1 - .22 * cohesion);
        _powder = Smooth(.67, .97, loose) * (1 - cohesion) * (1 - Smooth(4, 14, pace));
        depth += .029 * _powder * Smooth(.32, 1.5, stress) * Smooth(.4, 4.8, spin);
        double fill = Smooth(.048, .13, cut) * (1 - Smooth(6, 18, pace));
        depth += fill * give * Smooth(.16, 1.14, stress) * .048;
        depth += caught * (.032 + .058 * loose);
        depth += .063 * loose * Smooth(2, 9, -approach);
        depth = Min(depth, Min(radius * .39, Max(0, _leg.Sag - gap)));
        double rate = depth > previous ? 13 + 6 * give : 8 - 3 * give;
        rate += Min(21, Abs(approach) * 4 + pace * .67);
        return Mix(previous, depth, 1 - Exp(-rate * _dt));
    }

    public double Load(double normalSpeed, double sinkRate, double gap, double compression, double loose,
        double bend, bool failure, bool wasDown, double previous)
    {
        double closing = normalSpeed + Clamp(sinkRate, -.46, .94) * .64;
        double progressive = 1 + .116 * Max(0, -normalSpeed - 2);
        if (!_quad && closing > 0 && _leg.Touchdown > 0)
            progressive += .35 * loose * Smooth(0, .20, _leg.Touchdown);
        Bend = bend;
        if (_wear)
        {
            if (gap < -_leg.Travel && normalSpeed < -7)
                Bend = Min(1, bend + Smooth(7, 17, -normalSpeed) * _dt * 6);
            progressive *= (1 - .43 * Bend) * (failure ? .42 : 1);
        }
        double load = Clamp(_leg.Spring * (_leg.Sag + compression) * (1 - .31 * Bend)
            - _leg.Damper * closing * progressive * (closing < 0 ? _leg.Bump : _leg.Rebound), 0, _leg.Load * 25);
        if (_leg.Grounded && wasDown && _turn.GroundSpeed > 10 && !_leg.Flying && _leg.Touchdown <= 0 && !_turn.Lever)
        {
            double limit = previous + _leg.Load * (_quad ? 1.5 : 1.13);
            if (load > limit) load = Mix(load, limit, .85 * _turn.Rack * Smooth(10, 24, _turn.GroundSpeed));
        }
        return load;
    }

    private readonly record struct Patch(bool Driven, double Loose, double Depth, double Slip,
        double Side, double Area, double Plow, double Load, double Cohesion)
    {
        public double Trench => Smooth(.004, .135, Depth);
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
        double lateral = 1.29 - .31 * p.Loose + .65 * p.Plow;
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
        return (mu, bite, lateral);
    }

    private void Driven(in Patch p, ref double mu, ref double bite, ref double lateral)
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
        bite *= 1 - .42 * _turn.Oversteer;
        mu *= 1 - .18 * _turn.Oversteer;
        lateral *= 1 - .86 * _turn.Oversteer;
        double breakaway = .08 + .113 * _turn.Press;
        if (_quad)
        {
            double loss = .32 - .09 * _turn.Pace * Smooth(1.95, 2.6, _turn.Wheelbase);
            double grip = 1 - .59 * _turn.Pace * Smooth(1.9, 2.46, _turn.Wheelbase) * (1 - Smooth(.78, 1, _throttle));
            lateral *= 1 - loss * _turn.TurnIn * _turn.Press * Max(_throttle, 0) * grip;
            breakaway += .058 * (1 - _turn.Pace) * (1 - Smooth(1.35, 1.95, _turn.Wheelbase));
        }
        breakaway += .024 * Smooth(.74, 1, _throttle) * (1 - _turn.Pace);
        double scour = .083 * Smooth(.15, .36, p.Depth) * Smooth(1, 8, Abs(p.Slip));
        lateral *= 1 - Min(.96, _drift * (.55 + .245 * p.Loose + scour) + _turn.Slide * breakaway);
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

    public Vector2 Traction(bool driven, Vector4 layers, double depth, double slip, double side,
        double area, double plow, double load, double cohesion, double cover, double salt, Vector3 plane,
        double treadLoss, double edge, double previousSide, double caught, Vector3 forward, double engine)
    {
        var p = new Patch(driven, layers.X, depth, slip, side, area, plow, load, cohesion);
        var (mu, bite, grip) = Material(p, cover, salt, layers.W, plane.Y, treadLoss);
        double lateral = -side * grip * _mass * (_quad ? 10.1 : 9.1) / (_quad ? 4 : 2);
        if (driven) Driven(p, ref mu, ref bite, ref lateral);
        lateral += Clamp(edge, -.37, .37) * load * .58 * p.Trench;
        double delay = .012 + p.Loose * (driven ? .022 : .017);
        SideForce = Mix(previousSide, lateral, 1 - Exp(-_dt / delay));
        double support = Support(p);
        double budget = support * mu;
        Wall = caught * Smooth(.4, 3, Abs(side));
        double wedge = support * (plow * .62 * Smooth(.16, 2.5, Abs(side)) + Wall * .91);
        double flow = Smooth(.6, 4.8, Abs(side));
        double edgeBite = (driven ? .24 : .30) * flow * _turn.Pace * (1 - .65 * _drift);
        wedge += support * edgeBite * (.46 + .54 * p.Loose);
        double sideBudget = budget * (driven ? .88 : .94);
        if (driven)
        {
            wedge += support * .215 * _turn.Press * _turn.Press * _turn.TurnIn * _turn.Pace * flow;
            sideBudget *= 1 - .85 * _turn.Oversteer;
        }
        else wedge += support * (.24 + .42 * _turn.Pace * _turn.Press) * _turn.Press *
            Smooth(1, 5, Abs(side)) * _turn.TurnIn;

        // Spend the lateral part of the friction ellipse before committing
        // any thrust. Excess axle torque remains at the wheel.
        float y = (float)Clamp(SideForce, -sideBudget, sideBudget);
        float x = (float)(slip * _leg.Load * bite);
        double spare = Sqrt(Max(0, budget * budget - (double)y * y));
        if (driven && slip > 0 && _climb > 0 && _pitch > -.27)
        {
            double yield = load * (1.32 - .59 * Smooth(.12, .25, forward.Dot(plane)));
            spare = Min(spare + .12 * _climb * load, Mix(budget, yield, Smooth(0, .48, _climb)));
        }
        if (driven && slip > 0 && !_digging && _throttle > .5 && _turn.Breakout <= .7)
        {
            double heel = Smooth(.5, 2.5, slip) * (1 - Smooth(8, 18, slip));
            heel *= 1 - Smooth(1.5, 5, Abs(side));
            heel *= (1 - _drift) * (1 - _frontHold) * (1 - _turn.Oversteer);
            heel *= 1 - Smooth(.14, .34, Abs(forward.Y));
            heel *= 1 - Smooth(0, .2, Abs(_pitch));
            double thrust = Smooth(8, 20, engine / (_mass / (_quad ? 2 : 1)));
            spare += load * (.115 + .183 * thrust + .072 * p.Loose) * heel;
            x = (float)(x * (1 + _climb * .39));
        }
        x = (float)Clamp(x, -spare, spare);
        if (driven) wedge *= 1 - .12 * Smooth(3, 13, slip) * _turn.Slide * p.Loose;
        y = (float)(y - Sign(side) * wedge * (driven ? 1 - _drift * .38 - _turn.Slide * .14 - .43 * _turn.Oversteer : 1));
        if ((_leg.Flying && _leg.Air > .32) || _leg.Touchdown > 0)
        {
            double settling = _leg.Flying ? 1 : Smooth(0, .24, _leg.Touchdown);
            double scrub = settling * Smooth(2, 12, Abs(side)) * (.47 + .53 * p.Loose);
            double limit = Min(load, _leg.Load * (1.25 + .5 * cohesion)) * (2.06 - .71 * scrub);
            y = (float)Mix(y, Clamp(y, -limit, limit), scrub * .52);
        }
        return new Vector2(x, y);
    }

    public double WheelSpeed(double speed, double torque, double push, double radius, bool driven, double brake)
    {
        double inertia = driven || _quad ? WheelInertia : .85;
        speed = Clamp(speed + (torque - push * radius) * _dt / inertia, -46, 75 / radius);
        double rearBrake = _drift * 580 * (1 - .81 * _turn.Slide);
        double braking = driven ? brake * 340 * (1 - _frontHold) + rearBrake : brake * 480;
        braking *= BrakeStrength[_kind];
        if (_digging && driven) braking = 0;
        return Mathf.MoveToward(speed, 0, _dt * (braking + (Abs(_throttle) > .1 ? .36 : 1.6)) / inertia);
    }
}
