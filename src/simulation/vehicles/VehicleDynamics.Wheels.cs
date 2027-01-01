using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    private Tire[] _wheels = [];
    public Vector3 Force { get; private set; }
    public Vector3 Moment { get; private set; }
    public Vector3 Surface { get; internal set; }
    public int Contacts { get; internal set; }
    public int Fronts { get; private set; }
    public double LandingSpeed { get; private set; }
    public double BankLoad { get; private set; }
    // Readings of a hole the driven wheels have dug, for the rider's pose, the
    // hints and other players. The forces come from the sand itself.
    public double RutDepth { get; set; }
    public bool Digging { get; set; }
    public double Dug { get; set; }
    public double Dust { get; set; }
    public double SandWork { get; private set; }
    public double Pulse { get; private set; }

    // Rock, planks and concrete under a passage with a little dust on them.
    private static readonly Vector4 Paved = new(.06f, 0, 1, .5f);

    // The mean depth of the mud under the tires in this tick, from 0 to 1, and how
    // hard the driven ones dig themselves in.
    private double _mire, _excavation;

    private double FloorAt(SandSimulation sand, Tire w, Vector3 center, double surface)
    {
        var basis = Orientation;
        double x = center.X, z = center.Z;
        // A tire bridges whatever is smaller than its own footprint, such as the
        // lug marks of the wheel before it. The bed behind the axle is its own
        // cut and says nothing about what comes.
        const int Lugs = 6;
        var ahead = basis.Z * (float)(w.radius * .7 / Lugs * Sign(_speed));
        var span = basis.X * (float)(w.width * Footprint * .3);
        double tread = 0;
        for (int i = 0; i < Lugs; i++, span = -span)
        {
            // Sand thrown up in a ridge is loose all through and falls away
            // under the tire that crosses it.
            double raised = sand.Offset(x + ahead.X * i + span.X, z + ahead.Z * i + span.Z, center.Y);
            tread += raised > 0 ? raised * (1 - w.loose) : raised;
        }
        return surface + tread / Lugs;
    }

    private double Sidewall(SandSimulation sand, Tire w, Vector3 center, Vector3 left, double speed, double planar,
        double slip, double surfaceCut)
    {
        // Every metre slid sideways digs the tire further in and every metre
        // rolled lets it climb out, so a slow slide bites as surely as a fast one.
        // A spinning tread keeps sweeping its own edge away.
        double across = speed * speed / Sqrt(speed * speed + slip * slip + .01) * Smooth(.2, 1, Abs(speed)) * _dt;
        double rolled = Sqrt(Max(0, planar * planar - speed * speed)) * _dt;
        double ridge = 0, berm = 0;
        if (across > 0)
        {
            var edge = center + left * Sign(speed) * (float)(w.width * Footprint * .5 + .095);
            double floor = Min(.13, Max(0, -surfaceCut - .075));
            double bite = 1 - Smooth(6, 18, Abs(_speed));
            double bank = sand.Offset(edge.X, edge.Z, edge.Y);
            ridge = Smooth(.015, .136, bank + .84 * floor * bite);
            berm = Smooth(.015, .16, bank);
        }
        double pressure = .64 + .34 * w.loose + .52 * ridge;
        w.caught = (w.caught + across / .5 * pressure) / (1 + across / .5 + rolled / 1.3);
        return berm;
    }

    // Keep track of the hole under the driven wheels. Whoever spins in one and
    // gets nowhere is stuck. A front brake held on purpose digs for a while
    // first, and settling into the hole does not count as leaving it.
    private void ReadHole()
    {
        double pace = new Vector2(Velocity.X, Velocity.Z).Length();
        Digging = FrontHold > .3 && Grounded && Abs(_wheels[^1].speed) * _wheels[^1].radius > 3 && pace < 2.3;
        double deep = Smooth(.08, .4, RutDepth) * (1 - Smooth(1, 4, pace));
        Dug = Mix(Dug, deep, 1 - Exp(-_dt * 4));
        BogLevel = Clamp(BogLevel + _dt * (_excavation * Mix(.3, .085, FrontHold) - Min(2.4, Max(0, pace - .15) * 1.64)), 0, 1);
        Bogged = BogLevel > (Bogged ? .53 : .90);
    }

    private void Pickup(Tire w, double load)
    {
        double rolling = Abs(w.speed) * w.radius;
        double pickup = 0;
        if (load > 10 && w.contact)
        {
            double pressure = Clamp(load / _rest, 0, 1.4);
            double stir = Smooth(.1, 6, rolling + w.slip);
            pickup = pressure * w.loose * stir * (1.7 + .13 * Min(20, w.slip));
            Dust += _dt * pickup * (.013 + .017 * w.plow) * (1 - Dust) / _wheels.Length;
        }
        w.grit += _dt * (pickup * (1 - w.grit) - w.grit * Smooth(4, 44, rolling) * 3.7);
    }

    // What of a tire is in the water that the one before it left, and which way its axle
    // points along the surface.
    private (WheelImmersion Wet, Vector3 Left) Immersion(Tire tire, Wash wash, double hubY, double lead)
    {
        var basis = Orientation;
        var axle = basis.X.Rotated(basis.Y, (float)tire.steer);
        var left = new Vector3(axle.X, 0, axle.Z);
        left = left.LengthSquared() > .0001f ? left.Normalized() : Vector3.Right;
        var wet = WheelImmersion.Measure(wash.Depth, hubY, tire.radius, tire.width, !_quad, axle.Y, wash.Surface);
        double speed = Velocity.Dot(basis.Z);
        if (tire.front || lead <= 0 || wet.Height <= 0 || speed <= 0) return (wet, left);
        var front = _wheels[tire.anchor.X < 0 ? 1 : 0];
        double transit = Wheelbase / speed;
        double drift = Velocity.Dot(basis.X) + .5 * Spin.Dot(basis.Y) * (front.anchor.Z + tire.anchor.Z);
        double offset = front.anchor.X - tire.anchor.X - drift * transit;
        return (wet.InWake(lead, front.width, tire.width, offset, transit), left);
    }

    // The casing is pushed at the hub, the flank where it is wet and the lugs at the
    // foot of the tire. What lifts it goes through the leg. Water that a flank shoves
    // aside has to be set moving, so sliding holds a machine back as well.
    private WaterPush WaterLoad(Tire tire, in WheelImmersion wet, Vector3 left)
    {
        var hub = Orientation * tire.anchor + Orientation.Y * (float)tire.compression;
        var forward = left.Cross(Vector3.Up);
        var motion = Velocity + Spin.Cross(hub) - _current;
        double across = (motion + Spin.Cross(Vector3.Up * (float)wet.Center)).Dot(left);
        var push = Stroke(tire, wet, motion.Dot(forward), across, -motion.Dot(_face) - tire.hop);
        var way = new Vector3(motion.X, 0, motion.Z).Normalized();
        var flank = left * (float)push.Across - way * (float)(.75 * Abs(push.Across));
        var thrust = forward * (float)push.Thrust;
        var force = flank + thrust - way * (float)push.Heap;
        Force += force;
        Moment += hub.Cross(force) + Vector3.Up.Cross(flank * (float)wet.Center - thrust * (float)tire.radius);
        _held -= force.Dot(Orientation.Z);
        return push;
    }

    // What the tire makes of the water. The casing folds under a blow and passes on
    // no more than two and a half times its load at rest, so whoever comes down hard
    // goes through the surface however fast they are. The lugs only find hold
    // in the water that this tire and all before it push along, and never more than
    // presses on the tire. No engine beats the drag with that.
    private WaterPush Stroke(Tire tire, in WheelImmersion wet, double along, double across, double sinking)
    {
        var push = wet.Push(along, across, sinking);
        double whole = Min(1, 2.5 * _rest / (push.Lift + push.Damping * Max(0, sinking)));
        double lift = whole * push.Lift, damping = whole * push.Damping;
        // The share of that water which the lugs throw behind them, more with paddles
        // and less with a hardpack tread.
        double lugs = Tread == 2 ? .5 : .8 + (Tread == 1 && !tire.front ? .15 * Paddle : 0);
        double hold = lugs * Min(Max(0, lift + damping * sinking), push.Heap + _ahead / (_quad ? 2 : 1));
        // A tenth of slip finds most of the hold, and the wheel gives way to it within
        // the tick. A wheel that stands still shovels nothing.
        double rim = tire.speed * tire.radius, over = rim - along;
        double slack = .1 * (Abs(along) + 1) + _dt * tire.radius * tire.radius / Flywheel(tire.front) * hold;
        double thrust = hold * over / Sqrt(over * over + slack * slack) * Min(1, Abs(rim) / (Abs(along) + .1));
        across = push.Across;
        if (tire.front)
        {
            _ahead += push.Heap;
            // Nobody can hold the bars against all of it. The front wheel turns aside.
            across /= 1 + Abs(across) / (.3 * _rest);
        }
        return new(push.Heap, across, lift, damping, thrust);
    }
}
