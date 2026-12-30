using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using static Slipcrest.Simulation.MathEx;
using static Slipcrest.Rendering.Vehicles.RiderStance;
using Array = Godot.Collections.Array;

namespace Slipcrest.Rendering.Vehicles;

/// <summary>Per-rig visual suspension, steering and tire response. Never writes to the solver.</summary>
public partial class RunningGear : RefCounted
{
    private readonly record struct Wheel(Node3D Hub, Node3D Mount, Basis Rest, Node3D Piston,
        Node3D Caliper, GeometryInstance3D[] Rubber, Node3D[] Arms);
    private sealed record Drive(Node3D Clamp, Node3D Slider, Node3D Shock, Node3D Wrap,
        Node3D[] Runs, Node3D[] Plates, Vector3 Crown);

    private static readonly StringName Profile = "profile", Pickup = "pickup", Scrub = "scrub";
    private Node3D _frame = null!, _bar = null!;
    private Basis _handle;
    private Node3D[] _forks = [], _needles = [];
    private Drive? _drive;
    private Wheel[] _wheels = [];
    private float[] _loads = [];
    public float[] Travel { get; private set; } = [];

    // Imported nodes are resolved once at assembly time. Paused replay can
    // overwrite their transforms and resume without rebinding the rig.
    private static T[] Nodes<T>(Array array) where T : Node3D
    {
        var nodes = new T[array.Count];
        for (int i = 0; i < nodes.Length; i++) nodes[i] = (T)array[i].AsGodotObject()!;
        return nodes;
    }

    public void Bind(Node3D frame, Node3D bar, Basis handle, Array forks, Array needles, int count)
    {
        _frame = frame;
        _bar = bar;
        _handle = handle;
        _forks = Nodes<Node3D>(forks);
        _needles = Nodes<Node3D>(needles);
        _wheels = new Wheel[count];
        Travel = new float[count];
        _loads = new float[count];
        _drive = null;
    }

    internal Vector3 HubPosition(int index) => _wheels[index].Hub.GlobalPosition;

    public void BindWheel(int i, Node3D hub, Basis rest, Node3D piston, Node3D caliper, Array rubber, Array arms)
    {
        _wheels[i] = new(hub, hub.GetParentNode3D(), rest, piston, caliper, Nodes<GeometryInstance3D>(rubber), Nodes<Node3D>(arms));
    }

    public void BindDrive(Node3D clamp, Node3D slider, Node3D shock, Node3D wrap, Array chain, Transform3D handle)
    {
        var runs = Nodes<Node3D>(chain);
        _drive = new(clamp, slider, shock, wrap, runs, [runs[0].GetChild<Node3D>(0), runs[1].GetChild<Node3D>(0)],
            handle.AffineInverse() * new Vector3(0, 1.116f, .365f));
    }

    private void Deform(int i, in Wheel wheel, VehicleDynamics m, Tire tire, int pressure, double response)
    {
        var down = wheel.Hub.GlobalBasis.Transposed() * -m.Orientation.Y;
        var bottom = new Vector2(down.Y, down.Z).Normalized();
        double load = tire.contact ? tire.force * _wheels.Length / (m.Mass * VehicleDynamics.Gravity) : m.Parked ? 1 : 0;
        double stiffness = pressure switch { 1 => .075, 2 => .015, _ => .031 };
        _loads[i] = (float)Mix(_loads[i], stiffness * Min(1.54, Sqrt(Max(0, load))), response);
        double flex = _loads[i] * Sqrt(tire.area / m.ContactArea);
        double free = (tire.footprint - 1) * .72 + .065 * tire.bend;
        var profile = new Vector4(bottom.X, bottom.Y, (float)flex, (float)free);
        var scrub = new Vector2((float)(tire.sidewall * flex), (float)tire.tread_loss);
        foreach (var rubber in wheel.Rubber)
        {
            rubber.SetInstanceShaderParameter(Profile, profile);
            rubber.SetInstanceShaderParameter(Pickup, tire.grit);
            rubber.SetInstanceShaderParameter(Scrub, scrub);
        }
    }

    private static void Chain(Drive drive, Vector3 rear, double angle)
    {
        // Common external tangents of the two sprockets. Two links per
        // period keep the inner and outer plates alternating during replay.
        var head = new Vector3(.098f, .414f, -.156f);
        var hub = rear + Vector3.Right * .098f;
        var axis = hub.DirectionTo(head);
        var lift = axis.Cross(Vector3.Right);
        double taper = (.122 - .04) / hub.DistanceTo(head);
        double phase = Mathf.Wrap(angle * 48 / Tau, -1d, 1d);
        var wrap = new Basis(Vector3.Right, (float)(phase * Tau / 48));
        drive.Wrap.Transform = new(new Basis(Vector3.Right, lift, axis) * wrap, rear);
        for (int i = 0; i < 2; i++)
        {
            var radial = axis * (float)taper + lift * (float)Sqrt(1 - taper * taper) * (i == 0 ? 1 : -1);
            Segment(drive.Runs[i], hub + radial * .122f, head + radial * .04f, .576f, lift);
            drive.Plates[i].Position = drive.Plates[i].Position with { Y = (float)(phase * (i == 0 ? -.016 : .016)) };
        }
    }

    private static void Wishbones(in Wheel wheel, int kind, Tire tire, Vector3 loc)
    {
        float side = Sign(loc.X);
        bool front = tire.front;
        var upper = kind switch
        {
            2 => new Vector3(side * .322f, front ? .811f : .836f, front ? 1.148f : -.895f),
            3 => new Vector3(side * .165f, front ? .563f : .667f, front ? .604f : -.478f),
            4 => front ? new Vector3(.414f * side, .966f, 1.214f) : new Vector3(.468f * side, 1.093f, -1.015f),
            5 => front ? new Vector3(.529f * side, 1.196f, 1.456f) : new Vector3(.568f * side, 1.326f, -1.383f),
            _ => new Vector3(loc.X * .45f, .578f, loc.Z)
        };
        var upright = loc - Vector3.Right * (float)(side * tire.width * .32);
        var leg = upright + Vector3.Down * (kind switch { 4 or 5 => .097f, 2 => .071f, _ => .042f });
        var (x, y, span, height) = kind switch
        {
            2 => (.218f, .381f, .272f, .143f),
            4 => (.249f, .433f, .286f, .195f),
            5 => (.343f, .53f, .322f, .195f),
            _ => (.117f, .264f, .123f, .091f)
        };
        var inboard = new Vector3(x * side, y, loc.Z);
        var up = Vector3.Up * height;
        Segment(wheel.Piston, upper, leg, 1, Vector3.Forward);
        Segment(wheel.Arms[0], inboard + Vector3.Back * span, leg, 1, Vector3.Down);
        Segment(wheel.Arms[1], inboard - Vector3.Back * span, leg, 1, Vector3.Down);
        Segment(wheel.Arms[2], inboard + up, leg + up, 1, Vector3.Back);
        Segment(wheel.Arms[3], inboard, loc, 1, Vector3.Down);
        wheel.Arms[4].Position = leg + up * .5f;
        wheel.Arms[4].Scale = Vector3.One * height;
    }

    private static void Bike(in Wheel wheel, Drive drive, Tire tire, Vector3 loc)
    {
        wheel.Caliper.Transform = new(wheel.Rest, wheel.Hub.Position);
        if (tire.front)
        {
            Segment(wheel.Piston, drive.Crown, wheel.Hub.Position, 1, Vector3.Back);
            var rake = wheel.Piston.Basis.Orthonormalized();
            drive.Clamp.Transform = new(rake, drive.Crown);
            drive.Slider.Transform = new(rake, wheel.Hub.Position);
        }
        else
        {
            Segment(wheel.Piston, new(0, .457f, -.222f), loc, .533f, Vector3.Down);
            var clevis = wheel.Piston.Transform * (Vector3.Down * .117f);
            Segment(drive.Shock, new(0, .845f, -.099f), clevis, 1, Vector3.Back);
            Chain(drive, loc, tire.angle);
        }
    }

    public void Sync(Node3D root, VehicleDynamics m, SandSimulation sand, RiderStance rider, int pressure,
        double dt, bool showroom, double testTravel)
    {
        bool snap = dt <= 0 || dt > .1 || m.Parked || showroom || root.Position.DistanceSquaredTo(m.Position) > 64;
        double response = snap ? 1 : 1 - Exp(-34 * dt);
        root.Transform = new(m.Orientation, showroom ? m.Position - Vector3.Up * (float)testTravel : m.Position);
        var steering = new Basis(Vector3.Up, (float)m.Steer);
        if (m.Caged)
        {
            steering = new Basis(Vector3.Back, (float)(-2.2 * m.Steer));
            double speed = m.Velocity.Length() * 3.6 * .621371192;
            _needles[0].Rotation = _needles[0].Rotation with { Z = (float)(2.27 * (Clamp(speed / 60, 0, 2) - 1)) };
            _needles[1].Rotation = _needles[1].Rotation with { Z = (float)(2.27 * (Clamp(m.Rpm / 5000, 0, 2) - 1)) };
        }
        _bar.Basis = _handle * steering;
        foreach (var fork in _forks) fork.Rotation = fork.Rotation with { Y = (float)m.Steer };

        var frame = _frame.GlobalTransform;
        double compression = 0;
        for (int i = 0; i < _wheels.Length; i++)
        {
            ref readonly var wheel = ref _wheels[i];
            var tire = m.Wheels[i];
            double delta = tire.compression;
            if (showroom) delta = testTravel;
            else if (m.Parked)
            {
                var patch = m.Position + m.Orientation * (tire.anchor - Vector3.Up * (float)tire.radius);
                double rise = sand.TireHeight(patch.X, patch.Z) - patch.Y - .006;
                delta = Clamp(rise / Max(.5, m.Orientation.Y.Y), -tire.sag, tire.travel - tire.sag);
            }
            // Bound contact chatter without leaving a stale hub pose after landing.
            Travel[i] = (float)Clamp(Mix(Travel[i], delta, response), delta - .025, delta + .025);
            delta = Travel[i];
            compression += delta;
            var loc = tire.anchor + Vector3.Up * (float)(m.Com + delta);
            if (tire.front && !m.Quad) loc.Z -= (float)(delta * .19);
            if (m.Quad) Wishbones(wheel, m.Kind, tire, loc);
            wheel.Hub.Transform = new(wheel.Rest * new Basis(Vector3.Right, (float)tire.angle), wheel.Mount.ToLocal(frame * loc));
            Deform(i, wheel, m, tire, pressure, response);
            if (m.Quad) wheel.Caliper.Position = wheel.Hub.Position;
            else Bike(wheel, _drive!, tire, loc);
        }
        rider.Pose(m, sand, compression / _wheels.Length, _bar.Transform);
    }
}
