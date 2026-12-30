using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    // How much a rider can do in the air. Throw is the reach of a body that
    // hangs off the machine, Catch how strongly the assist steadies it and Rim
    // the share of a wheel's inertia that sits in the wheel. The rest is in the
    // gears and shafts behind it, which mostly turn some other way.
    private readonly record struct Airtime(double Throw, double Catch, double Rim);
    private static readonly Airtime[] Airtimes =
    [
        new(1, 1.15, .6), new(.82, 1, .3), new(.545, .8, .65), new(.94, 1, .42), new(.512, .8, .55), new(.464, .8, .7)
    ];
    public Vector3 LaunchDirection { get; set; } = Vector3.Back;
    public Vector2 AirHold { get; set; }

    // Nothing holds a machine in the air. It keeps the turn it left the ground
    // with, spinning wheels pass theirs on and a rider can throw it further.
    private void Flight(Vector3 local, double turn, double roll)
    {
        var basis = Orientation;
        if (!Flying)
        {
            LaunchDirection = new Vector3(Velocity.X, 0, Velocity.Z).Normalized();
            if (LaunchDirection.IsZeroApprox())
                LaunchDirection = new Vector3(basis.Z.X, 0, basis.Z.Z).Normalized();
        }
        ref readonly var air = ref Airtimes[_kind];
        AirHold = new Vector2(
            Abs(turn) > .6 && turn * BarInput < 0 ? (float)(AirHold.X + _dt) : 0,
            Abs(roll) > .6 && roll * LeanInput > 0 ? (float)(AirHold.Y + _dt) : 0);
        // Steering for the landing hardly turns the body. A long pull on the
        // bars, or one with the rear brake held, is a spin or a whip.
        double commit = Max(Smooth(.29, .81, AirHold.X), .7 * Drift);
        double yaw = -turn * Mix(.6, 3.94, commit);
        double bank = LeanInput * Mix(1.72, 4.41, Smooth(.48, .88, AirHold.Y));
        var rates = new Vector3((float)(PitchInput * 4.08), (float)yaw, (float)bank) * (float)Mix(.62, 1, Smooth(.42, .92, air.Throw));
        // Pure yaw is world vertical. Mixed commands are body-relative.
        double tilt = Max(Abs(PitchInput), Abs(LeanInput));
        double pure = (1 - Smooth(.05, .35, tilt)) * Smooth(.3, .8, basis.Y.Y);
        var up = basis.Transposed() * Vector3.Up;
        rates += (up - Vector3.Up) * rates.Y * (float)pure;
        double effort = Sqrt(air.Throw);
        var accel = new Vector3(Throw(rates.X, local.X) * 5.8f, Throw(rates.Y, local.Y) * 7.7f, Throw(rates.Z, local.Z) * 7.1f) * (float)effort;
        // Whoever throws a flat spin rides it flat, against the pull of the wheels.
        double flat = commit * pure * Smooth(.3, .8, Abs(turn));
        accel.X = (float)Mix(accel.X, (rates.X - local.X) * 7.7, flat);
        accel.Z = (float)Mix(accel.Z, (rates.Z - local.Z) * 7.7, flat);
        if (AirAssist)
        {
            // A light hand. It slows a turn nobody asked for and leans the
            // machine towards its path, but never stops or levels it outright.
            double upright = Smooth(.12, .64, basis.Y.Y);
            var path = new Vector3(Velocity.X, 0, Velocity.Z).Normalized();
            double grade = Clamp(Atan2(Velocity.Y, Max(8, Abs(Velocity.Dot(basis.Z)))) * .55, -.26, .29);
            double pitch = Clamp(Asin(Clamp(basis.Z.Y, -1, 1)) - grade, -.5, .5);
            double lean = Clamp(Atan2(basis.X.Y, basis.Y.Y), -.5, .5);
            double align = basis.Z.Cross(path).Y * Smooth(.03, .65, basis.Z.Dot(path));
            double calm = 1 - Smooth(.02, .28, Max(tilt, Abs(turn)));
            var steady = new Vector3((float)(pitch * upright), (float)(align * upright), (float)(-lean * upright)) * 3 - local * 1.2f;
            accel += steady * (float)(air.Catch * calm);
        }
        Moment += basis * (Inertia * accel);
    }

    // A push never brakes a turn that already runs faster its way.
    private static float Throw(float rate, float have) => rate * (rate - have) > 0 ? rate - have : 0;
}
