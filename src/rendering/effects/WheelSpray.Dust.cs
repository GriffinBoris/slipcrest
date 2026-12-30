using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Rendering.Effects;

public partial class WheelSpray
{
    private readonly record struct Puff(Vector3 Start, Vector3 Velocity, double Age, double Life,
        double Density, float Seed, float Spread, double Flow, bool Jet, bool Water = false, bool Billow = false)
    {
        internal Vector3 Arc => Start + (Velocity + Vector3.Down * (float)(4.905 * Age))
            * (float)(Age / (1 + .06 * Age * Velocity.Length()));
    }

    // The last slots hold the trail that hangs behind a machine. It lives for
    // seconds, so the busy stream off the tires must not overwrite it.
    private const int Billows = 84, Bursts = DustCount - Billows;
    private readonly Puff[] _puffs = new Puff[DustCount];
    private int _trail = Bursts;
    private double _path;
    private readonly double[] _hold = new double[2], _scrape = new double[2];
    private static Vector3 Downwind => StormFront.Downwind;
    private static Vector3 Crosswind => StormFront.Crosswind;

    public void RiderContact(Vector3 at, Vector3 velocity, double dt) => Scrape(0, at, velocity, dt);

    private void Scrape(int slot, Vector3 at, Vector3 velocity, double dt)
    {
        double speed = velocity.Length();
        if (speed < 1.15 || dt <= 0) return;
        double intensity = Clamp(.18 + speed * .046, .22, 1);
        bool burst = _hold[slot] <= 0;
        _hold[slot] = .136;
        _scrape[slot] += dt * (14 + intensity * 34);
        if (burst) _scrape[slot] += 3 + 10 * intensity;
        var push = velocity.Slide(Vector3.Up).LimitLength(24) * .108f;
        while (_scrape[slot] >= 1)
        {
            _scrape[slot]--;
            var normal = Vector3.Up * _rng.RandfRange(.62f, burst ? 2.38f : 1.38f);
            var kick = push + normal + Vector3.Forward.Rotated(Vector3.Up, _rng.Randf() * Mathf.Tau) * 2.41f;
            var origin = at + kick.Slide(Vector3.Up) * .063f + Vector3.Up * .085f;
            _puffs[_head] = new(origin, kick, 0, _rng.RandfRange(.74f, 1.6f), intensity, _rng.Randf(), _rng.Randf(), 2.15, false);
            _head = (_head + 1) % Bursts;
            for (int i = 0; i < 9 && Active < Capacity; i++)
            {
                _skipped[Active] = false;
                var v = kick * _rng.RandfRange(.41f, 1.47f) + Vector3.Up * _rng.Randf();
                _packets[Active++] = new(origin, v, _rng.RandfRange(.35f, 1.23f), 0, 0);
            }
        }
    }

    private void EmitDust(VehicleDynamics m, double dt, double pickup, double intensity, double roost)
    {
        double fast = Smooth(8, 24, m.Velocity.Length()) * Smooth(.05, .54, pickup);
        double share = Min(.9, .72 * pickup + .63 * fast);
        double fan = Max(m.PowerOversteer, m.Powerslide) * pickup, tail = Max(_tail[1], Max(_tail[2], _tail[3]));
        _pending += dt * Max(.32, _streamScale) * (14 + intensity * 89 + roost * 29 + fast * 75 + fan * 60 + tail * 130);
        int count = (int)_pending;
        _pending -= count;
        for (int j = 0; j < count; j++)
        {
            _jetFraction += share;
            bool jet = _jetFraction >= 1 && pickup > 0;
            if (jet) _jetFraction--;
            int i = Wheel(m, jet);
            if (!_contact[i].HasValue) continue;
            if (_spray[i] > .06)
            {
                if (_rng.Randf() < .62f) EmitSheet(m, i, dt, (j + (double)_rng.Randf()) / count);
                continue;
            }
            double wet = m.Wheels[i].moisture;
            float side = _rng.RandfRange(-1, 1);
            var vel = Impulse(m, i, intensity, side * (jet ? .43 : 1));
            if (jet)
            {
                vel = vel.LimitLength((float)(8.6 + fast * 4)) * _rng.RandfRange(.81f, 1.18f);
                vel += m.Velocity * (float)(fast * _rng.RandfRange(.05f, .26f));
                vel = vel.Rotated(m.Orientation.X, (float)((.14 - .27 * (j + .5) / count) * _thrust[i]));
                vel += m.Orientation.X * (float)(side * _thrust[i] * .88);
                vel.Y += _rng.RandfRange(.52f, 1.43f);
            }
            else
            {
                vel *= _rng.RandfRange(.61f, 1.04f);
                vel += m.Orientation.X * side * 1.54f + m.Velocity * .044f;
                vel.Y += _rng.RandfRange(.17f, .58f);
            }
            double lag = (j + (double)_rng.RandfRange(.12f, .88f)) / count;
            var pos = Source(m, i, side, lag);
            // Wet clay leaves in the clods and strings of the thrown stream, not as dust.
            double damp = Smooth(.55, .92, wet);
            double life = jet ? _rng.RandfRange(.84f, 1.18f) - fast * .43 : _rng.RandfRange(.89f, 1.96f) * (.97 + .24 * pickup - .32 * wet);
            _puffs[_head] = new(pos, vel, dt * (lag - 1), life, intensity * (1 - (jet ? .88 : .95) * damp) * (1 + (jet ? .7 * Abs(_sideways[i]) : 0)) * (1 - (jet ? .30 : .62) * _loam),
                _rng.Randf(), _rng.Randf(), jet ? fast : 1.71 - .83 * roost, jet);
            _head = (_head + 1) % Bursts;
        }
        EmitTrail(m, dt, intensity, roost, fan + tail);
    }

    // Fines thrown clear of the tread hang in the air and drift off with the
    // wind. Lay them down by distance, so the cloud is as thick at any speed.
    private void EmitTrail(VehicleDynamics m, double dt, double intensity, double roost, double slide)
    {
        double pace = m.Velocity.Length();
        _path += dt * Max(.32, _streamScale) * (Smooth(2.5, 9, pace) * Min(pace, 21) + 7 * roost + 9 * Min(1, slide));
        while (_path >= 1.25)
        {
            _path -= 1.25;
            int i = Wheel(m, _rng.Randf() < .7f);
            if (!_contact[i].HasValue || _spray[i] > .06) continue;
            double dry = 1 - Smooth(.22, .74, m.Wheels[i].moisture);
            double density = Clamp(.34 + .5 * intensity + .3 * slide, 0, 1.15) * dry * (1 - .8 * _loam);
            if (density < .05) continue;
            float side = _rng.RandfRange(-1, 1);
            var velocity = m.Velocity * _rng.RandfRange(.10f, .24f) + m.Orientation.X * (side * 1.3f + (float)_sideways[i] * 1.6f);
            velocity.Y = _rng.RandfRange(.7f, 1.7f) + .9f * (float)roost;
            _puffs[_trail] = new(Source(m, i, side, _rng.Randf()) + Vector3.Up * .16f, velocity, 0, _rng.RandfRange(3.1f, 5.4f),
                density, _rng.Randf(), _rng.Randf(), 1, false, Billow: true);
            if (++_trail == DustCount) _trail = Bursts;
        }
    }

    // A tyre pushes a thin sheet of water out to each side before it breaks into
    // the drops drawn as grit.
    private void EmitSheet(VehicleDynamics m, int i, double dt, double lag)
    {
        var tire = m.Wheels[i];
        float scatter = _rng.RandfRange(-1, 1), rise = _rng.Randf();
        float fan = Min(8, m.Velocity.Length() * .31f + (float)Abs(tire.shear) * .12f);
        float side = m.Quad ? Sign(tire.anchor.X) : Sign(scatter);
        var velocity = m.Velocity.Slide(Vector3.Up) * (tire.front ? .30f : .09f)
            + m.Orientation.X * (fan * (side * .55f + scatter * .30f))
            + Vector3.Up * (.35f + fan * (.16f + .50f * rise));
        double density = Min(1.9, (.55 + .17 * fan) * (.5 + .7 * _spray[i]));
        bool tail = _rng.Randf() < .75f * _tail[i];
        if (tail) velocity = Rooster(m, i, scatter * .6f, rise);
        _puffs[_head] = new(Source(m, i, scatter, lag), velocity, dt * (lag - 1), tail ? _rng.RandfRange(.6f, 1.1f) : _rng.RandfRange(.34f, .66f),
            density, _rng.Randf(), _rng.Randf(), .12, true, true);
        _head = (_head + 1) % Bursts;
    }

    private void DrawDust(SandSimulation sand, double dt)
    {
        _clouds.Clear();
        for (int i = 0; i < DustCount; i++)
        {
            ref var puff = ref _puffs[i];
            if (puff.Life <= 0) continue;
            double age = puff.Age + dt;
            double f = age / puff.Life;
            if (f >= 1)
            {
                puff = default;
                continue;
            }
            puff = puff with { Age = age };
            double density = puff.Density;
            if (puff.Jet)
            {
                var arc = puff.Arc;
                if (puff.Velocity.Y < age * VehicleDynamics.Gravity && arc.Y < sand.Height(arc.X, arc.Z, arc.Y + .3))
                {
                    puff = default;
                    continue;
                }
                double span = (.127 + .23 * puff.Flow + (.75 + 1.13 * puff.Flow) * age) * (.83 + .41 * puff.Spread);
                double opacity = density * (.46 + .27 * puff.Flow) * (1 - Smooth(.28, 1, f));
                var data = new Color(-puff.Seed, puff.Spread + (puff.Water ? 2 : 0), (float)f, (float)opacity);
                if (puff.Water) _clouds.Add(arc, new((float)(span * 1.9), (float)(span * 1.5), 1), data, puff.Velocity + Vector3.Down * (float)(9.81 * age));
                else _clouds.add(arc, new((float)(span * 1.31), (float)span, 1), data);
                continue;
            }
            double radius = puff.Billow ? .55 + (2.3 + 1.9 * puff.Spread) * Pow(f, .62) : .157 + (1.07 + .85 * puff.Spread) * Sqrt(f) * density;
            var delta = sand.WindSince(age, puff.Start);
            var travel = Downwind * delta.X + Crosswind * delta.Y;
            var drift = travel * (float)(.51 * Smooth(0, .72, age)) + Vector3.Down * (float)(.24 * age);
            double eddy = Tau * puff.Spread + age * 4.17;
            drift += (Crosswind * (float)Sin(eddy) + Vector3.Up * (float)Cos(eddy)) * (float)(.19 * age);
            var point = puff.Start + puff.Velocity * (float)((1 - Exp(-3.74 * age)) / 3.74) + drift;
            double alpha = puff.Billow ? .50 * density * Smooth(0, .22, age) * Pow(1 - f, 1.35)
                : (1 - f) * (1 - f) * density * .089 * puff.Flow * (.46 + .54 * Smooth(0, .09, age));
            _clouds.add(point, new((float)(radius * 1.22), (float)radius, 1), new(puff.Seed, puff.Spread, (float)f, (float)alpha));
        }
        _clouds.draw(Multimesh);
    }

#if DEBUG
    // Diagnostics are excluded from player builds. Inspect one sample without
    // marshalling whole packet arrays or reading MultiMesh data back from the GPU.
    public int MaxGrit => Capacity;
    public int GrainsPerPacket => Grains;
    public int DustCapacity => DustCount;
    public int LiveDust => _clouds.Count;
    public int Budget => _limit;
    public double Remaining => _budget;
    public void Seed(long seed) => _rng.Seed = (ulong)seed;
    public Vector3 Point(int i) => _packets[i].Position;
    public Vector3 Speed(int i) => _packets[i].Velocity;
    public float PacketAge(int i) => _packets[i].Age;
    public bool IsJet(int i) => _puffs[i].Jet;
    public double JetAge(int i) => _puffs[i].Age;
    public Vector3 JetVelocity(int i) => _puffs[i].Velocity;
    public Vector3 JetArc(int i) => _puffs[i].Arc;
#endif
}
