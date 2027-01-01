using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

/// <summary>One powertrain per vehicle. Replay and live inputs advance the same state.</summary>
public partial class VehicleDynamics : RefCounted
{
    internal const double RpmPerRad = 60 / Tau;
    private const double Idle = 1400 / RpmPerRad;
    private double[] _ratios = [];
    private int _kind;
    private bool _quad;
    public double TorquePeak { get; set; }
    public double EngineInertia { get; set; }
    public double WheelInertia { get; set; }
    private double _dt, _speed;

    public double Omega { get; set; } = Idle;
    public double Boost { get; set; }
    public double Heat { get; set; }
    public double Clutch { get; set; }
    public double Shaft { get; set; }
    public double Rpm { get; set; } = 1400;
    public int Gear { get; set; } = 1;
    public double ShiftDelay { get; set; }

    private double Crank(double omega, double watts)
    {
        double band = Clamp(omega / TorquePeak, 0, 1);
        return watts * (.79 + .21 * band * (2 - band)) / Max(omega, TorquePeak);
    }

    private static double Delivery(double pressure, int induction, bool turbo) => induction switch
    {
        2 => .925 + .075 * pressure,
        1 => .727 + .273 * pressure,
        _ => turbo ? .745 + .255 * pressure : 1
    };

    public Vector2 Dyno(double revs, double watts, int induction, bool turbo)
    {
        double omega = revs / RpmPerRad;
        double pressure = induction == 2 ? Smooth(800, 3000, revs) : Smooth(1800, 5100, revs);
        double torque = Crank(omega, watts) * Delivery(pressure, induction, turbo) * (1 - Smooth(9330, 10250, revs));
        return new Vector2((float)(torque * omega / 745.7), (float)(torque * .737562));
    }
}
