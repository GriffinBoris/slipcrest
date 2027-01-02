using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Rendering.Effects;

public partial class WheelSpray
{
    // Fines that the air holds up. They leave as fast as the tread and the air stops them
    // within a few metres, later the faster they were. Then they swell, rise a little in
    // their own turbulence and drift off with the wind.
    private readonly record struct Puff(Vector3 Start, Vector3 Velocity, double Age, double Life,
        double Density, float Seed, float Spread, double Fresh, float Girth, Color Colour);

    // The last slots hold the trail behind a machine. It lives for seconds, so the
    // busy stream off the tires must not overwrite it.
    private const double Stops = 1.8, Apart = 1.4;
    // This much dust in one place is as thick as a cloud gets.
    private const double Crowd = .5;
    private const int DustCount = 160, Billows = 76, Bursts = DustCount - Billows;
    private readonly Puff[] _puffs = new Puff[DustCount];
    private int _head, _trail = Bursts;
    private double _path, _pending;
    private readonly double[] _hold = new double[2], _scrape = new double[2];
    // How wet rain has made the ground around the machine.
    private double _rained;
    private static Vector3 Downwind => StormFront.Downwind;
    private static Vector3 Crosswind => StormFront.Crosswind;

    public void RiderContact(Vector3 at, Vector3 velocity, double dt) => Scrape(0, at, velocity, dt);

    // A body or a machine that slides over the ground on its side.
    private void Scrape(int slot, Vector3 at, Vector3 velocity, double dt)
    {
        double speed = velocity.Length();
        if (speed < 1.15 || dt <= 0) return;
        var soil = Spoil.At(at, Max(_rained, Island.Moisture(at.X, at.Z)), out var colour);
        double intensity = Clamp(.18 + speed * .046, .22, 1);
        bool burst = _hold[slot] <= 0;
        _hold[slot] = .136;
        _scrape[slot] += dt * (8 + intensity * 18);
        if (burst) _scrape[slot] += 2 + 6 * intensity;
        var push = velocity.Slide(Vector3.Up).LimitLength(24) * .16f;
        for (; _scrape[slot] >= 1; _scrape[slot]--)
        {
            var kick = push + Vector3.Up * _rng.RandfRange(.62f, burst ? 2.38f : 1.38f)
                + Vector3.Forward.Rotated(Vector3.Up, _rng.Randf() * Mathf.Tau) * 2.41f;
            var origin = at + kick.Slide(Vector3.Up) * .063f + Vector3.Up * .085f;
            Raise(ref _head, 0, Bursts, new(origin, kick, 0, _rng.RandfRange(.8f, 1.7f), intensity * Max(.3, soil.Dust), _rng.Randf(), _rng.Randf(), .12, .8f, colour));
            for (int i = 0; i < 4; i++)
                AddClod(origin, kick * _rng.RandfRange(.5f, 1.5f) + Vector3.Up * _rng.Randf(), .003f + .009f * _rng.Randf() * soil.Clods, 0, soil, colour, 0);
        }
    }

    private void Raise(ref int next, int first, int end, in Puff puff)
    {
        _puffs[next] = puff;
        if (++next == end) next = first;
    }

    private void EmitDust(VehicleDynamics m, double dt, double roost)
    {
        double pace = m.Velocity.Length(), slide = m.Powerslide * roost;
        double stir = 0;
        for (int i = 0; i < m.Wheels.Length; i++)
            if (_contact[i].HasValue) stir = Max(stir, Full(i) * _soil[i].Dust);
        _pending += dt * Max(.32, _streamScale) * 86 * Smooth(0, .35, stir) * (.45 + .55 * roost);
        // Lay the trail down by distance, so the cloud is as thick at any speed.
        // A tire that only rolls raises a thin veil, so its puffs lie closer.
        _path += dt * Max(.32, _streamScale) * (Smooth(2.5, 9, pace) * pace * (2 - Smooth(0, .35, stir)) + 9 * roost + 9 * Min(1, slide));
        for (; _pending >= 1; _pending--) Lift(m, dt, roost, false);
        for (; _path >= Apart; _path -= Apart) Lift(m, dt, roost, true);
    }

    // From 0 to 1 how much a tire tears loose. More than its fill raises no more dust.
    private double Full(int i) => 1 - Exp(-_amount[i] / 2.5);

    // The busiest tire raises the most.
    private int Dustiest(VehicleDynamics m)
    {
        double sum = 0;
        for (int i = 0; i < m.Wheels.Length; i++) if (_contact[i].HasValue) sum += Full(i) + .02;
        sum *= _rng.Randf();
        for (int i = 0; i < m.Wheels.Length; i++)
            if (_contact[i].HasValue && (sum -= Full(i) + .02) <= 0) return i;
        return -1;
    }

    private void Lift(VehicleDynamics m, double dt, double roost, bool billow)
    {
        int i = Dustiest(m);
        if (i < 0 || _drops[i] > .06f) return;
        ref readonly var soil = ref _soil[i];
        double pace = m.Velocity.Length(), full = Full(i);
        double density = soil.Dust * Clamp(1.1 * full + .10 * Smooth(4, 16, pace), 0, 1.2);
        if (density < .035) return;
        float side = _rng.RandfRange(-1, 1), lag = _rng.Randf();
        var kick = _cut[i].Kick + m.Orientation.X * (float)(side * _cut[i].Spread);
        kick = .75f * kick * (billow ? _rng.RandfRange(.5f, .95f) : _rng.RandfRange(.35f, 1.15f)) + m.Velocity * _rng.RandfRange(.03f, .16f);
        // Some of it stays low, so the cloud hangs together from the ground up.
        kick.Y = Mathf.Max(kick.Y, 0) * _rng.RandfRange(.05f, 1.15f) + .3f;
        var from = Source(m, i, side, lag) + Vector3.Up * .1f;
        // Who rides in circles comes back into their own dust. Air that is full takes up less,
        // so the cloud lasts but never closes. Who hardly gets on sits in it, and it stays thinner yet.
        density *= Exp(-Hangs(from + Way(kick, .5)) / (Crowd * (.2 + .8 * Smooth(3, 11, pace))));
        // Behind a fast machine the air is so torn that the dust spreads at once.
        var puff = new Puff(from, kick, dt * (lag - 1), billow ? _rng.RandfRange(2.8f, 5.2f) * (.55 + .45 * full) : _rng.RandfRange(.9f, 1.7f),
            density, _rng.Randf(), _rng.Randf(), .12 + .013 * pace, (billow ? 1.25f + .55f * (float)roost : .78f) * (.8f + 1.5f * (float)m.Wheels[i].width), Fine(_colour[i], soil.Hard));
        if (billow) Raise(ref _trail, Bursts, DustCount, puff);
        else Raise(ref _head, 0, Bursts, puff);
    }

    // How far the air lets dust come in this time.
    private static Vector3 Way(Vector3 velocity, double age)
    {
        double speed = velocity.Length();
        return speed < .01 ? default : velocity * (float)(Stops / speed * Log(1 + speed * age / Stops));
    }

    // How much dust hangs around a place already.
    private double Hangs(Vector3 at)
    {
        double sum = 0;
        foreach (ref readonly var puff in _puffs.AsSpan())
        {
            if (puff.Life <= 0) continue;
            double reach = .5 + puff.Girth, near = 1 - at.DistanceSquaredTo(puff.Start + Way(puff.Velocity, Max(.5, puff.Age))) / (reach * reach);
            if (near > 0) sum += puff.Density * near * Pow(1 - Max(0, puff.Age) / puff.Life, 1.25);
        }
        return sum;
    }

    // Stone grinds to a pale grey powder, whatever colour the weather has given it.
    private static Color Fine(Color c, float hard)
    {
        float grey = c.Luminance;
        return c.Lerp(new(grey, grey, grey), .7f * hard) + new Color(.10f, .094f, .088f, 0) * Mathf.Exp(-grey / .09f);
    }

    private void DrawDust(SandSimulation sand, double dt)
    {
        Dust.Clear();
        for (int i = 0; i < DustCount; i++)
        {
            ref var puff = ref _puffs[i];
            if (puff.Life <= 0) continue;
            double age = puff.Age + dt, f = age / puff.Life;
            if (f >= 1)
            {
                puff = default;
                continue;
            }
            puff = puff with { Age = age };
            double radius = puff.Fresh + puff.Girth * (.95 + .6 * puff.Spread) * Pow(Max(0, f), .55);
            var delta = sand.WindSince(Max(0, age), puff.Start);
            var travel = Downwind * delta.X + Crosswind * delta.Y;
            var drift = travel * (float)(.51 * Smooth(0, .72, age)) + Vector3.Up * (float)(.10 * age);
            var point = puff.Start + Way(puff.Velocity, Max(0, age)) + drift;
            double thick = puff.Density * Smooth(-.03, .24, age) * Pow(1 - f, 1.25);
            SprayBatch.Puff(Dust.Add(), point, radius * 2, radius * 2, puff.Colour, puff.Seed, puff.Spread, f, thick);
        }
        Dust.Draw();
    }
}
