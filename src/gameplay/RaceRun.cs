using Godot;
using Slipcrest.Simulation.Vehicles;
using static System.Math;

namespace Slipcrest.Gameplay;

/// <summary>One rider's timed run. The HUD and online scoreboards read these fields.</summary>
public partial class RaceRun : RefCounted
{
    public int next { get; internal set; }
    public double finished { get; internal set; }
    public double rise { get; internal set; }
    public double score { get; set; }
    public double sixty { get; internal set; }
    public double trap { get; internal set; }
    public string tricks { get; private set; } = "";
    public double flash { get; private set; }
    public Vector3 rotation { get; private set; }
    public double pending { get; set; }
    public bool invalid { get; private set; }
    public HeronRun? Fork { get; internal set; }
    internal Vector2 Last;
    internal readonly List<Transform3D> Samples = new();
    private double _whip, _settle;
    private bool _airborne;

    public void Recover(Vector2 point, bool race)
    {
        Last = point;
        rotation = Vector3.Zero;
        _airborne = false;
        pending = 0;
        if (!race) return;
        invalid = true;
        sixty = 0;
    }

    private static int RoundPoints(double value) => (int)Round(value, MidpointRounding.AwayFromZero);

    public void Style(VehicleDynamics m, double dt)
    {
        flash -= dt;
        if (m.Disabled > 0)
        {
            pending = 0;
            _airborne = false;
            return;
        }
        if (m.Flying)
        {
            if (!_airborne)
            {
                rotation = Vector3.Zero;
                _whip = 0;
            }
            // Body-space rolls and flips, world-space spins.
            var rate = m.Orientation.Transposed() * m.Spin;
            rotation += new Vector3(rate.X, m.Spin.Y, rate.Z) * (float)dt;
            var dir = new Vector2(m.Orientation.Z.X, m.Orientation.Z.Z);
            var launch = new Vector2(m.LaunchDirection.X, m.LaunchDirection.Z);
            _whip = Max(_whip, Abs(launch.AngleTo(dir)));
        }
        else if (_airborne && m.Touchdown > .2)
        {
            int flips = (int)Floor((Abs(rotation.X) + .86) / Tau);
            int rolls = (int)Floor((Abs(rotation.Z) + .45) / Tau);
            int spins = (int)Floor((Abs(rotation.Y) + .88) / Tau);
            bool whip = _whip > .54 && Abs(rotation.X) < 1.8 && flips + rolls + spins == 0;
            pending += RoundPoints(m.LastAir * 120 + m.LastDistance * 2) +
                900 * flips + 750 * rolls + 720 * spins + (whip ? 280 : 0);
            _settle = .28;
            tricks = flips > 0 ? rotation.X < 0 ? "BACKFLIP" : "FRONT FLIP" :
                rolls > 0 ? "ROLL" : spins > 0 ? $"{360 * spins}° SPIN" : whip ? "WHIP" : "AIR";
        }
        _airborne = m.Flying;
        if (pending > 0 && m.Grounded)
        {
            _settle -= dt;
            if (_settle <= 0)
            {
                score += pending;
                tricks += $"   +{RoundPoints(pending)}";
                pending = 0;
                flash = 1.6;
            }
        }
        if (m.Stunt.Length > 0 && m.Grounded && m.Velocity.Length() > 2)
        {
            score += dt * 96;
            if (flash <= .1)
            {
                tricks = m.Stunt.ToUpperInvariant();
                flash = .25;
            }
            return;
        }
        double angle = m.DriftAngle();
        if (angle <= 0) return;
        double speed = new Vector2(m.Velocity.X, m.Velocity.Z).Length();
        score += dt * speed * Min(Sin(angle), .55) * 15;
        if (flash <= .1 && pending == 0)
        {
            tricks = $"DRIFT   {RoundPoints(angle * 180 / PI)}°";
            flash = .25;
        }
    }
}
