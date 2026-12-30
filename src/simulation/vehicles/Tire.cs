using Godot;

namespace Slipcrest.Simulation.Vehicles;

// Shared state for suspension, drive, replay and network pose serialization.
// Property names are part of the stored ride and tuning protocol.
public partial class Tire : RefCounted
{
    public Vector3 anchor { get; set; }
    public double radius { get; set; }
    public double width { get; set; }
    public bool front { get; set; }
    public double compression { get; set; }
    // How fast the hub moves up against the body.
    public double hop { get; set; }
    public double sag { get; set; }
    public double travel { get; set; }
    public double spring { get; set; }
    public double bump { get; set; }
    public double rebound { get; set; }
    public double ramp { get; set; }
    public double bar { get; set; }
    public bool contact { get; set; }
    public double force { get; set; }
    public double speed { get; set; }
    public double angle { get; set; }
    public double slip { get; set; }
    public double shear { get; set; }
    public Vector3 hit { get; set; }
    public Vector3 previous { get; set; }
    // Where a locked tire bit into the ground.
    public Vector3 stand { get; set; }
    public Vector3 roost { get; set; }
    public double sink { get; set; }
    public double loose { get; set; }
    public double moisture { get; set; }
    public double lateral_slip { get; set; }
    public double plow { get; set; }
    public double grit { get; set; }
    public double sidewall { get; set; }
    public double bend { get; set; }
    public double psi { get; set; }
    public double footprint { get; set; } = 1;
    public double area { get; set; } = 1;
    public bool failure { get; set; }
    public double tread_loss { get; set; }
    public double caught { get; set; }
    public double side_force { get; set; }
    public double strike { get; set; }
    public double steer { get; set; }

    public static Tire Build(double x, double y, double z, double radius, double width) =>
        new() { anchor = new((float)x, (float)y, (float)z), radius = radius, width = width, front = z > 0 };
}
