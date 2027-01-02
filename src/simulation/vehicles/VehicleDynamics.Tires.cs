using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    // The weight each wheel carries at rest on level ground, all alike.
    private double _rest;
    // What the leg of the wheel at hand pushes with, and the water on its tire.
    private double _strut, _float;

    // The sand yields under the load the tire really puts on it. Reach is how
    // far the tire overlaps the undisturbed bed.
    private double Sink(Tire w, double reach, double approach, double cohesion, double mud, double bottom)
    {
        double previous = w.sink, width = w.width, area = w.area, radius = w.radius, loose = w.loose;
        double speed = w.speed, caught = w.caught;
        double stress = Max(0, w.force / _rest - approach * .073);
        stress *= .21 / (width * area) * Sqrt(.33 / radius) * (_rest / 890);
        double spin = Abs(speed * radius - _speed);
        double pace = Abs(_speed);
        double flotation = 1 - .61 * Smooth(2, 20, pace);
        if (Tread == 1 && !w.front) flotation *= .78;
        else if (Tread == 2) flotation *= 1.16;
        double depth = (.012 + .065 * loose) * Sqrt(Min(2.5 / Sqrt(area), stress));
        depth *= flotation + .38 * Smooth(1, 12, spin);
        double give = loose * loose * (1 - cohesion) * flotation;
        depth *= (1 + .31 * give) * (1 - .22 * cohesion);
        double powder = Smooth(.67, .97, loose) * (1 - cohesion) * (1 - Smooth(4, 14, pace));
        depth += .029 * powder * Smooth(.32, 1.5, stress) * Smooth(.4, 4.8, spin);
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
            sink = Mix(sink, Min(previous < depth ? Max(sink, creep) : creep, Max(0, reach)), mud);
        }
        return sink;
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
    // solved in small steps with the body carried along. Stay is what the anti-roll
    // bar pushes with, up how upright the wheel meets the ground.
    // Water pushes on the same wheel, so the leg feels it as it feels the ground,
    // and rising is how fast the body leaves it. Returns the mean push of the
    // ground and leaves those of the leg and the water in _strut and _float.
    private double Carry(Tire w, double reach, double leaving, double up, double stay, double cling, in WaterPush water, double rising)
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
        double x = w.compression, rate = w.hop, bend = w.bend;
        double tired = Wear ? (1 - .43 * bend) * (w.failure ? .42 : 1) : 1;
        _strut = _float = 0;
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
            double leg = w.spring * (w.sag + x * firm) * (1 - .31 * bend) + stay;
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
                    _float += lift / Steps;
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
            _strut += leg / Steps;
            load += ground / Steps;
            if (Wear && squash > rim)
                bend = Min(1, bend + Smooth(7, 17, -leaving) * step * 6);
        }
        w.compression = x;
        w.hop = rate;
        w.bend = bend;
        return Clamp(load, 0, _rest * 25);
    }

    // One pass packs the floor of a rut. It then carries more weight, but the
    // grains still shear, so a machine cannot lean on the track it is cutting.
    private static double Shearing(double loose, double packed) =>
        Smooth(.10, .48, loose / (1 - .82 * packed) * (1 - .35 * packed));

    // A blow crushes the ground and the tire. Neither holds or drags any
    // harder in proportion, so a landing keeps most of its speed.
    private double Purchase(double load) => load - .7 * Max(0, load - 2 * _rest);

    private double Flywheel(bool front) => front && !_quad ? .85 : WheelInertia;
}
