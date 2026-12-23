using Godot;
using static System.Math;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    private static readonly double[] AirControl = [1, .82, .545, .94, .512, .464];
    public Vector3 LaunchDirection { get; set; } = Vector3.Back;

    public void Flight(Basis basis, Vector3 velocity, Vector3 inertia, Vector3 local, bool launching, bool assist,
        double turn, double roll, double bar, double lean, double gas, double brake)
    {
        if (launching)
        {
            if (assist && turn * bar < -.18) Carve = -Sign(bar);
            LaunchDirection = new Vector3(velocity.X, 0, velocity.Z).Normalized();
            if (LaunchDirection.IsZeroApprox())
                LaunchDirection = new Vector3(basis.Z.X, 0, basis.Z.Z).Normalized();
        }
        double control = AirControl[_kind];
        Moment += AirMoment(basis, velocity, inertia, local, turn, roll, bar, lean, assist, control);
        Moment += basis.X * (float)Reaction * (assist ? .44f : .88f);
        if (!assist) return;
        // The launch frame stays horizontal through flips, so assisted
        // corrections can move the landing point without adding lift.
        var side = LaunchDirection.Cross(Vector3.Up);
        double desired = turn * (_quad ? 5.85 : 6.72);
        double lateral = Clamp((desired - velocity.Dot(side)) * 1.32, -5.9, 5.9);
        Force += side * (float)_mass * (float)lateral * (float)control;
        Force += LaunchDirection * (float)_mass * (float)(1.55 * gas - 4.1 * brake) * (float)control;
    }
}
