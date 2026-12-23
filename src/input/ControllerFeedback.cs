using Godot;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Input;

// One filter per local controller. This survives swapping a vehicle.
public partial class ControllerFeedback : RefCounted
{
    private static readonly double[] Power = [0, .48, 1, 1.48];
    private double _delay, _previousLoad;
    private Vector2 _texture;

    public void Reset()
    {
        _delay = _previousLoad = 0;
        _texture = default;
    }

    // High-frequency strength, low-frequency strength, duration in seconds.
    public Vector3 Pulse(VehicleDynamics body, double previousImpact, double dt, int setting)
    {
        _delay -= dt;
        if (setting <= 0 || setting >= Power.Length) return default;
        double gain = Power[setting];
        if (body.Impact > Max(.16, previousImpact + .025))
        {
            double shock = Smooth(.14, .98, body.Impact);
            _delay = .095 + .09 * shock;
            return new((float)(.27 * shock * gain), (float)Min(.94, .6 * shock * gain), (float)(_delay * .72));
        }
        if (!body.Grounded || body.Disabled > 0)
        {
            _texture = default;
            _previousLoad = 0;
            return default;
        }
        var v = body.Velocity;
        double roll = Smooth(1.6, 16, new Vector2(v.X, v.Z).Length());
        double shear = 0, bump = 0, caught = 0, soft = 0;
        foreach (var wheel in body.Wheels)
        {
            if (!wheel.contact) continue;
            double support = Smooth(0, body.Mass * 9.81 * .28, wheel.force);
            shear = Max(shear, Smooth(4, 21, Abs(wheel.slip)) * support);
            bump = Max(bump, wheel.strike * support);
            caught = Max(caught, Min(1, wheel.caught));
            soft = Max(soft, wheel.loose);
        }

        double spin = shear * Smooth(.28, .94, Abs(body.Throttle));
        double rough = Clamp(body.SurfacePulse * .6 + body.SideLoad * .45 + bump, 0, 1);
        double load = Clamp(body.Work, 0, 1);
        double edge = Max(0, load - _previousLoad);
        _previousLoad = Mix(_previousLoad, load, 1 - Exp(-dt * 11));
        // Chatter on crust. A loaded sidewall produces a slower thump.
        double grain = (.026 * load + .11 * rough + .09 * edge) * roll * (1.23 - .46 * soft);
        double weight = (.018 * load + .052 * rough + .08 * edge + .057 * caught + .023 * soft * rough) * roll;
        var goal = new Vector2((float)(grain + spin * .104), (float)(weight + .024 * spin));
        _texture = _texture.Lerp(goal, (float)(1 - Exp(-dt * 26)));
        if (_delay > 0 || _texture.Length() * gain < .017) return default;
        _delay = .16 - .075 * Max(roll * rough, spin);
        return new((float)(_texture.X * gain), (float)(_texture.Y * gain), (float)(.03 + .018 * rough));
    }
}
