using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

/// <summary>What the ground leaves on the machine and its rider. The physics
/// never reads it back. Heights are in metres above the foot of the tires.</summary>
public partial class VehicleDynamics
{
    // Mud is how much clings to the machine and Damp how fresh it still is.
    public double Mud { get; set; }
    public double Damp { get; set; }
    // The last crossing washed everything clean up to Tide. Rinse is the part
    // of that still showing. Soak is the height up to which water still drips.
    public double Rinse { get; set; }
    public double Tide { get; set; }
    public double Soak { get; set; }
    private double _draft;

    /// <summary>A machine moved by received poses takes the ground from the
    /// local map, so nothing about its mud has to be sent.</summary>
    public void Weather(SandSimulation sand, double dt)
    {
        _mire = 0;
        double level = double.NegativeInfinity;
        foreach (var w in _wheels)
        {
            var hub = Position + Orientation * w.anchor;
            var wash = sand.Moist(hub.X, hub.Z, hub.Y);
            if (w.contact) _mire += Slurry(wash) / _wheels.Length;
            if (wash.Depth > 0) level = Max(level, wash.Surface);
        }
        _draft = level - Position.Y + Com;
        Grime(dt, sand.Rainfall(Position.X, Position.Z, Position.Y));
    }

    // Water runs off a machine as high as its rider's helmet, in metres.
    private const double Head = 2.4;

    // Rain is in millimetres an hour.
    private void Grime(double dt, double rain)
    {
        double thrown = 0, sand = 0;
        foreach (var w in _wheels)
        {
            if (!w.contact) continue;
            double stir = Smooth(.5, 9, Abs(w.speed) * w.radius + w.slip) / _wheels.Length;
            thrown += stir;
            sand += stir * w.loose * (1 - w.moisture);
        }
        double fresh = _mire * thrown;
        Mud += dt * .14 * fresh * (1 - Mud);
        Damp = Max(0, Damp + dt * (.7 * fresh * (1 - Damp) - 1 / 105.0));
        // Dry clay cracks and drops off in flakes, faster on a moving machine.
        Mud *= 1 - dt * (1 - Damp) * (.0025 + .006 * thrown);
        Rinse = Max(0, Rinse - dt * (.16 * fresh + .013 * sand));
        // A downpour wets everything from the top down and slowly washes it.
        double pours = Smooth(0, 60, rain);
        Damp = Max(Damp, pours * Mud);
        Mud *= 1 - dt * .012 * pours;

        // A new start stands on dry ground.
        double level = Parked ? 0 : Max(0, _draft);
        double splash = Smooth(.03, .12, level) * .3 * Smooth(2, 10, Velocity.Length());
        Soak = Max(Max(0, Soak - dt * (.012 + .05 * Soak)), Mix(Soak, level + splash, 1 - Exp(-6 * dt)));
        Soak = Mix(Soak, Max(Soak, Head), 1 - Exp(-.5 * pours * dt));
        if (level < .06) return;
        // A shallow puddle leaves the line of an earlier, deeper crossing alone.
        if (Rinse < .02) Tide = level;
        if (level < .7 * Tide) return;
        Tide = Max(Tide, level);
        Rinse = Mix(Rinse, 1, 1 - Exp(-2.5 * dt));
        Mud *= 1 - dt * Smooth(.5, 1.4, level);
    }
}
