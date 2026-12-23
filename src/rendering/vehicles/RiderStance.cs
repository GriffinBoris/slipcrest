using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Rendering.Vehicles;

/// <summary>Rider inertia in chassis space. Advance only when the ride clock moves.</summary>
public partial class RiderStance : RefCounted
{
    private double _clock = -1;
    private Vector3 _location, _velocity;
    private double _surge, _corner, _pressure, _extension, _catch, _glance, _incline, _bank;
    private double _nod, _rebound, _rateY, _stroke, _previousSag, _brace, _outside;
    private Vector2 _transfer;
    public double Prepare { get; private set; }

    private void Sample(VehicleDynamics m, SandSimulation sand, double compression)
    {
        double dt = m.RideTime - _clock;
        bool reset = _clock < 0 || m.Parked || dt < 0 || dt > .33 ||
            _location.DistanceTo(m.Position) > 2 + 100 * Max(0, dt);
        if (!reset && (dt <= 0 || m.Disabled > 0)) return;
        _clock = m.RideTime;
        _location = m.Position;
        if (reset)
        {
            _surge = _corner = _pressure = Prepare = _extension = _catch = _glance = _incline = _bank = 0;
            _nod = _rebound = _rateY = _stroke = _brace = _outside = 0;
            _transfer = Vector2.Zero;
            _previousSag = compression;
            _velocity = m.Velocity;
            return;
        }

        double damping = 1 - Exp(-dt * 11.5), quick = 1 - Exp(-dt * 23);
        var basis = m.Orientation;
        double speed = m.Velocity.Dot(basis.Z);
        var travel = new Vector3(m.Velocity.X, 0, m.Velocity.Z);
        double rate = travel.Length(), rolling = Smooth(.9, 7, speed);
        // Remove gravity before estimating acceleration on the rider.
        var force = (m.Velocity - _velocity) / (float)(dt * VehicleDynamics.Gravity) + Vector3.Up;
        _velocity = m.Velocity;
        double drive = m.Grounded ? Clamp(force.Dot(basis.Z), -1, 1) : 0;
        double yaw = m.Spin.Dot(basis.Y);
        double turn = m.Grounded ? Clamp(yaw * speed / VehicleDynamics.Gravity, -1, 1) : 0;
        _surge = Mix(_surge, drive, damping);
        _corner = Mix(_corner, turn, damping);
        _pressure = Mix(_pressure, Clamp(compression / m.Sag, -.95, 1.2), quick);
        _catch = Mix(_catch, m.Impact, quick);
        double piston = Clamp((compression - _previousSag) / dt, -2, 2);
        _previousSag = compression;
        _stroke = Mix(_stroke, piston, quick);
        double bump = Smooth(.08, 1.24, Abs(_stroke)) * rolling;
        double chop = Smooth(.12, .82, m.SurfacePulse) * rolling;
        double target = m.Grounded ? Max(bump, .78 * chop) : 0;
        _brace = Mix(_brace, target, target > _brace ? quick : 1 - Exp(-dt * 4.4));

        // Load the outside peg under cornering and compensate for axle load transfer.
        double lateral = m.Velocity.Dot(basis.X);
        double slip = Clamp(lateral / Max(rate, 3), -.65, .65);
        _outside = Mix(_outside, m.Grounded ? Clamp(turn * .72 - slip * .53, -1, 1) * rolling : 0, damping);
        var load = Vector2.Zero;
        double support = 0;
        foreach (var tire in m.Wheels)
        {
            if (!tire.contact) continue;
            support += tire.force;
            load += new Vector2(Sign(tire.anchor.X), Sign(tire.anchor.Z)) * (float)tire.force;
        }
        load = support > .15 * m.Mass * VehicleDynamics.Gravity ? load / (float)support : Vector2.Zero;
        double lean = Clamp(_outside - .48 * load.X, -1, 1) * rolling;
        double fore = Clamp(load.Y + .44 * m.Brake, -1, 1) * rolling;
        _transfer = _transfer.Lerp(m.Grounded ? new Vector2((float)lean, (float)fore) : Vector2.Zero, (float)(1 - Exp(-dt * 8.5)));

        double exit = Atan2(lateral, Max(5, speed)) * rolling;
        double aim = m.Steer * .62 + m.BarInput * .24 * rolling + .47 * exit + .10 * yaw;
        _glance = Mix(_glance, Clamp(aim, -.62, .62), damping);
        double level = Smooth(.13, .76, basis.Y.Y);
        _incline = Mix(_incline, basis.Z.Y * level, damping);
        _bank = Mix(_bank, basis.X.Y * level, damping);
        int steps = Max(1, (int)Ceiling(dt * 120));
        double h = dt / steps;
        for (int i = 0; i < steps; i++)
        {
            _rateY += h * (440 * (-.032 * _catch - .012 * _pressure - _rebound) - 23 * _rateY);
            _rebound = Clamp(_rebound + h * _rateY, -.055, .028);
        }
        _nod = Mix(_nod, _catch + .33 * _pressure - .64 * _rateY, damping);
        if (m.Caged) return;

        // A broad terrain sample ignores individual tread marks. Anticipate the
        // landing plane ahead of the chassis when extending the rider's legs.
        double ready = 0, reach = 0;
        if (m.Grounded && rate > 3)
        {
            var point = m.Position + travel * (float)(Clamp(rate * .245, 2, 9) / rate);
            var span = travel * (float)(1.35 / rate);
            var before = point - span;
            var after = point + span;
            double slope = (sand.Base(after.X, after.Z) - sand.Base(before.X, before.Z)) / 2.7;
            ready = Smooth(.015, .118, slope - m.Velocity.Y / rate) * rolling;
        }
        else if (!m.Grounded)
        {
            const double lead = .17;
            var there = m.Position + m.Velocity * (float)lead;
            double gap = there.Y - .5 * VehicleDynamics.Gravity * lead * lead - m.Com - sand.Base(there.X, there.Z);
            double extend = (1 - Smooth(-.14, .42, gap)) * Smooth(.3, 3, -m.Velocity.Y);
            reach = Smooth(.012, .108, m.Air) * (.36 + .64 * extend);
        }
        Prepare = Mix(Prepare, ready, damping);
        _extension = Mix(_extension, reach, quick);
    }

    private Vector3 Hips(VehicleDynamics m, Vector3 ankle)
    {
        double rest = m.Kind == 3 ? .825 : m.Quad ? .90 : 1.067;
        double load = Smooth(0, .86, m.Breakout);
        double weight = m.PitchInput * Mix(.053, .027, Smooth(0, .14, m.Air));
        double x = _corner * (m.Quad ? .079 : .037) - m.LeanInput * .056 - _outside * .016 - _transfer.X * .022;
        double z = -.224 + weight + .063 * _surge + .04 * Prepare + .029 * _extension;
        z -= .036 * _transfer.Y + .052 * m.Brake + .038 * m.Tuck - .035 * load;
        double lift = m.Tuck * .046 + .064 * Prepare + .054 * _extension - .033 * _pressure;
        lift += _rebound + .045 * Max(0, m.PitchInput) + .031 * m.Brake - .10 * _catch;
        lift += _brace * .068 - .016 * Max(0, _stroke);
        double forward = Max(0, z + .215);
        double dx = Abs(x) + ankle.X - .102, dz = z - ankle.Z;
        double dy = Sqrt(Max(0, .781 * .781 - dx * dx - dz * dz));
        double y = Min(rest + Max(.24 * forward, lift), ankle.Y + dy);
        return new((float)x, (float)y, (float)z);
    }

    private Basis Shoulders(VehicleDynamics m)
    {
        double pitch, tilt;
        if (m.Caged)
        {
            pitch = -.032 + .096 * _catch - _surge * .061 + _pressure * .037;
            tilt = _corner * .072 - m.Steer * .057 - _transfer.X * .039;
        }
        else
        {
            pitch = .343 + .26 * m.Tuck + .178 * _catch + .101 * _surge;
            pitch += .156 * m.PitchInput + .168 * Prepare + .15 * Smooth(0, .86, m.Breakout);
            pitch += .121 * _incline - .087 * m.Brake + .06 * _pressure;
            pitch += .088 * _brace + .031 * _stroke + .065 * _transfer.Y;
            tilt = -.077 * _transfer.X - .071 * _outside + .191 * m.LeanInput - m.Steer * .22 - (m.Quad ? .208 : .052) * _corner;
        }
        return new Basis(Vector3.Back, (float)tilt) * new Basis(Vector3.Up, (float)(.32 * _glance)) * new Basis(Vector3.Right, (float)pitch);
    }

    private Transform3D Helmet(VehicleDynamics m, Basis chest, Vector3 seat)
    {
        double pitch = .068 + _incline * .67 + _nod * .119 + m.PitchInput * .074;
        var neck = chest.Y * .516f;
        double angle = Atan2(chest.Y.Z, chest.Y.Y);
        pitch = Clamp(pitch, angle - .645, angle + .32);
        double roll = -_bank * .73 + Atan2(-chest.Y.X, chest.Y.Y) * .24;
        var gaze = new Basis(Vector3.Back, (float)roll) * new Basis(Vector3.Up, (float)_glance) * new Basis(Vector3.Right, (float)pitch);
        var head = chest.Slerp(gaze, .46f) * new Vector3(0, .143f, .018f);
        return new(gaze, seat + neck + head);
    }
}
