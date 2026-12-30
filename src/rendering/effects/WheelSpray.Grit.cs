using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Rendering.Effects;

public partial class WheelSpray
{
    private readonly double[] _spray = new double[4], _tail = new double[4];

    // Sample signed shear before the next wheel impulse. A coasting, locked
    // or unloaded tire cannot produce a powered fan.
    public double LoadedWheels(VehicleDynamics m, SandSimulation sand)
    {
        double pickup = 0;
        double rolling = Smooth(.18, 2, new Vector2(m.Velocity.X, m.Velocity.Z).Length());
        _frontShare = rolling * Min(.62, .10 + .32 * m.Brake + m.Skid * .062 + .32 * m.Wheels[0].strike);
        bool driving = !m.ClutchPressed && Abs(m.Throttle) > .06;
        for (int i = 0; i < m.Wheels.Length; i++)
        {
            var tire = m.Wheels[i];
            _spray[i] = _thrust[i] = _sideways[i] = _tail[i] = 0;
            if (!tire.contact || tire.force < 5)
            {
                if (Skims(m, tire, sand, out var edge, out double cut)) pickup = Max(pickup, Splash(m, i, edge, cut, rolling));
                else _contact[i] = null;
                continue;
            }
            var at = tire.hit + Vector3.Up * (float)(tire.sink + .049);
            if (driving && !tire.front && !tire.roost.IsZeroApprox())
            {
                double load = Smooth(.04, 1, tire.force * m.Wheels.Length / (m.Mass * VehicleDynamics.Gravity));
                double slip = tire.shear * Sign(m.Throttle);
                double spin = Max(.74 * Smooth(.75, 3.95, slip), Smooth(1, 8, slip));
                if (tire.speed * m.Throttle <= 0) spin = 0;
                else
                {
                    double angle = Smooth(.4, 3.8, Abs(tire.lateral_slip));
                    _sideways[i] = Max(m.Powerslide, m.PowerOversteer) * angle * Sign(tire.lateral_slip) * load;
                }
                double pull = spin * load * Abs(m.Throttle) * (.67 + .33 * tire.loose);
                _thrust[i] = Max(pull, Abs(_sideways[i]));
                pickup = Max(pickup, _thrust[i]);
                if (m.RutDepth > .16 && _thrust[i] > 0)
                {
                    double deep = Smooth(.16, .65, m.RutDepth);
                    at += tire.roost.Slide(Vector3.Up).Normalized() * (float)(tire.radius * .68 * deep);
                    at.Y += (float)(deep * tire.radius * 1.16);
                    at.Y = (float)Max(at.Y, sand.Height(at.X, at.Z) + .033);
                }
            }
            // Reconstruct from the same contact pose for local and network riders.
            var water = sand.Water(tire.hit.X, tire.hit.Z, tire.hit.Y + tire.sink);
            double depth = water.Depth;
            if (depth > 0) pickup = Max(pickup, Splash(m, i, new(at.X, Max(at.Y, (float)water.Surface + .025f), at.Z), depth, rolling));
            else Place(i, at);
        }
        return pickup;
    }

    private void Place(int i, Vector3 at)
    {
        _origin[i] = _contact[i] is Vector3 last && last.DistanceSquaredTo(at) <= 25 ? last : at;
        _contact[i] = at;
    }

    // A tire on the water throws its spray from the waterline.
    private static bool Skims(VehicleDynamics m, Tire tire, SandSimulation sand, out Vector3 edge, out double cut)
    {
        edge = m.Position + m.Orientation * (tire.anchor + Vector3.Up * (float)tire.compression);
        cut = 0;
        var water = sand.Water(edge.X, edge.Z, sand.Height(edge.X, edge.Z));
        if (water.Depth <= 0) return false;
        cut = Min(water.Depth, water.Surface - edge.Y + tire.radius);
        edge.Y = (float)water.Surface + .025f;
        return cut > .003 && cut < 2.2 * tire.radius;
    }

    // Sheets to the sides from every tire, and a tall tail behind a driven one
    // that spins or skims.
    private double Splash(VehicleDynamics m, int i, Vector3 at, double depth, double rolling)
    {
        var tire = m.Wheels[i];
        double speed = m.Velocity.Length(), spin = Abs(tire.speed * tire.radius);
        _spray[i] = Smooth(.003, .13, depth) * Smooth(.2, 3, Max(speed, spin));
        if (!tire.front)
        {
            _tail[i] = Smooth(.003, .05, depth) * Max(Smooth(3, 16, spin - speed), .8 * Smooth(8, 20, speed));
            _spray[i] = Max(_spray[i], _tail[i]);
        }
        _frontShare = Max(_frontShare, .54 * rolling * _spray[i]);
        Place(i, at);
        return Max(.76 * _spray[i] * Smooth(1, 14, speed), .9 * _tail[i]);
    }

    private Vector3 Rooster(VehicleDynamics m, int i, float scatter, float rise) =>
        m.Velocity.Slide(Vector3.Up) * _rng.RandfRange(.10f, .30f) + m.Orientation.X * scatter * .9f
        + Vector3.Up * (float)((2.2 + 6.6 * rise) * (.4 + .6 * _tail[i]));

    public int Wheel(VehicleDynamics m, bool jet)
    {
        int rear = m.Quad ? 2 : 1;
        if (jet)
            return m.Quad && _thrust[3] > 0 && _rng.Randf() * (_thrust[2] + _thrust[3]) >= _thrust[2] ? 3 : rear;
        bool front = _rng.Randf() < _frontShare;
        int i = front ? 0 : rear;
        if (m.Quad)
        {
            i += (int)(_rng.Randi() & 1);
            if (!_contact[i].HasValue) i ^= 1;
        }
        if (!_contact[i].HasValue && _frontShare > 0)
        {
            i = front ? rear : 0;
            if (m.Quad && !_contact[i].HasValue) i ^= 1;
        }
        return i;
    }

    public Vector3 Source(VehicleDynamics m, int i, double side, double age)
    {
        var edge = m.Orientation.X * (float)(side * m.Wheels[i].width * .52);
        return _contact[i].GetValueOrDefault().Lerp(_origin[i], (float)age) + edge;
    }

    public Vector3 Impulse(VehicleDynamics m, int i, double intensity, double side)
    {
        var tire = m.Wheels[i];
        var kick = tire.roost;
        var basis = m.Orientation;
        double speed = m.Velocity.Dot(basis.Z);
        double flow = Smooth(.1, 13, Abs(speed));
        if (kick.IsZeroApprox())
        {
            kick = Vector3.Up * (float)(.55 + intensity) - basis.Z * (float)(Sign(speed) * intensity * 1.7);
            kick += basis.X * (float)Clamp(tire.lateral_slip * .32, -2.5, 2.5);
        }
        double fan = tire.plow * (.69 + .73 * flow) + tire.strike * 3;
        if (tire.front)
        {
            kick += m.Velocity.Slide(Vector3.Up) * .31f;
            kick += basis.X * (float)(side * (1.12 + fan * 1.86));
            kick.Y = (float)(.53 * kick.Y + .5 * fan);
        }
        else
        {
            kick += basis.X * (float)(side * fan);
            kick.Y += (float)(.51 * fan + .61 * flow * Max(0, m.Throttle));
            kick.Y += (float)(Min(7, .24 * Abs(tire.speed * tire.radius)) * _thrust[i] * flow);
            if (_sideways[i] != 0)
            {
                // A sliding tire pushes a wall of sand ahead of it and throws it high.
                kick += basis.X.Slide(Vector3.Up).Normalized() * (float)(_sideways[i] * Min(7, 1.8 + Abs(tire.lateral_slip) * .85));
                kick.Y += (float)(2.1 * Abs(_sideways[i]));
            }
        }
        return kick;
    }

    private void EmitGrit(VehicleDynamics m, double dt, double intensity, double roost)
    {
        double curtain = Max(m.PowerOversteer, m.Powerslide) * roost;
        _budget = Min(93, _budget + dt * _streamScale * (intensity * 845 + roost * 495 + curtain * 635));
        // A spectator can drop to a smaller budget with older packets in flight.
        int count = Min((int)_budget, Max(0, _limit - Active));
        _budget = Min(_budget - count, 1);
        var left = m.Orientation.X;
        for (int j = 0; j < count; j++)
        {
            int i = Wheel(m, false);
            if (!_contact[i].HasValue) continue;
            var tire = m.Wheels[i];
            float scatter = _rng.RandfRange(-1, 1);
            var kick = Impulse(m, i, intensity, scatter);
            double lag = (j + (double)_rng.Randf()) / count;
            var origin = Source(m, i, scatter, lag);
            double tip = _thrust[i], packet = _rng.Randf();
            double speed = _rng.RandfRange(.55f, (float)(1.18 + .16 * tip));
            double thrown = Smooth(2, 17, Abs(tire.shear)) * tip;
            double heavy = Smooth(.61, .96, packet) * (.4 + .6 * tire.moisture) * thrown;
            speed *= 1 - .26 * heavy;
            kick.Y *= (float)(1 + .19 * thrown * (1 - packet) - .26 * heavy);
            double sheet = Smooth(.56, .98, packet);
            kick.Y *= (float)(1 - .48 * sheet);
            kick += left * (float)(scatter * sheet * (1.4 + 2.8 * Abs(_sideways[i])));
            if (tip > 0)
            {
                double opening = .34 * tip * (1 - .46 * tire.moisture);
                kick = kick.Rotated(left, (float)(opening * _rng.RandfRange(-.64f, .7f)));
                kick += left * (float)(scatter * opening * 3.1);
            }
            var velocity = kick.LimitLength(13.5f) * (float)speed + left * (float)(scatter * (.48 + .65 * roost))
                + Vector3.Up * _rng.RandfRange(-.21f, .33f);
            velocity *= (float)(1 - .16 * tire.moisture);
            double size = .49 + .28 * tip + (1.58 + .52 * tire.loose) * Pow(packet, 2.9 - .7 * tip);
            size *= 1 + .61 * tire.moisture + .29 * Abs(_sideways[i]) + .43 * heavy;
            bool water = _spray[i] > 0 && _rng.Randf() < _spray[i];
            if (water)
            {
                float fan = Min(8, m.Velocity.Length() * .31f + (float)Abs(tire.shear) * .12f);
                float side = m.Quad ? Sign(tire.anchor.X) : Sign(scatter);
                velocity = m.Velocity.Slide(Vector3.Up) * (tire.front ? .32f : .11f)
                    + left * (fan * (side * .59f + scatter * .42f))
                    + Vector3.Up * (float)(.5 + fan * (.21 + .76 * packet));
                if (_rng.Randf() < .8f * _tail[i]) velocity = Rooster(m, i, scatter, (float)packet);
                size = .83 + 1.6 * packet;
            }
            _skipped[Active] = false;
            _packets[Active++] = new(origin, velocity, (float)size, (float)Max(tire.moisture, .7 * _loam), (float)(dt * (lag - 1)), water);
        }
    }

    public void Spray(VehicleDynamics m, SandSimulation sand, double dt, double intensity, double roost)
    {
        if (intensity > 0) EmitGrit(m, dt, intensity, roost);
        else _budget = 0;
        _lifetime = 1.15 - Max(.56 * Smooth(9, 28, m.Velocity.Length()), Min(.5, m.Air));
        var air = sand.AirAt(m.Position);
        int count = 0;
        for (int i = 0; i < Active; i++)
        {
            var packet = _packets[i];
            double age = packet.Age + dt;
            if (age > _lifetime) continue;
            var v = packet.Velocity;
            float size = packet.Size, wet = packet.Moisture;
            double fine = 1 - Smooth(.48, 2.7, size);
            var relative = v - air * (float)(.064 + .29 * fine * (1 - .72 * wet));
            float step = (float)Min(dt, age);
            double drag = (.073 + .105 * fine) * (1 - .41 * wet) * relative.Length();
            var dv = (Vector3.Down * (float)VehicleDynamics.Gravity - relative * (float)drag) * step;
            var p = packet.Position + (v + .5f * dv) * step;
            v += dv;
            bool skipped = _skipped[i];
            if (v.Y < .4)
            {
                double floor = sand.Height(p.X, p.Z);
                if (p.Y < 1.55f && p.Z < Coast.Blend || sand.Flooded && Wash.Contains(p.X, p.Z))
                    if (p.Y <= Surf.Waterline(p.X, p.Z, sand.SeaClock, sand.Flooded)) continue;
                if (p.Y <= floor)
                {
                    // One skip for a sufficiently fast, dry, glancing impact.
                    if (skipped || v.LengthSquared() < 14 || size * 23.17 % 1 >= .27 * (1 - wet)) continue;
                    var n = sand.Normal(p.X, p.Z);
                    double approach = -v.Dot(n);
                    var tangent = v.Slide(n);
                    if (approach < .35 || tangent.LengthSquared() < 3.24) continue;
                    skipped = true;
                    p.Y = (float)(floor + .018);
                    v = tangent * .52f + n * (float)Min(1.4, .25 + approach * .21);
                    size *= .57f;
                }
            }
            _skipped[count] = skipped;
            _packets[count++] = new(p, v, size, wet, (float)age, packet.Water);
        }
        Active = count;
        Draw(_packets.AsSpan(0, count), _lifetime);
    }
}
