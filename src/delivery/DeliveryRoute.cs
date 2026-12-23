using Godot;
using Slipcrest.Simulation.Multiplayer;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Delivery;

/// <summary>Delivery, Six Pack, moving traffic and static obstacle contacts for the district.</summary>
public partial class DeliveryRoute : RefCounted
{
    private Vector2[] _sites = [];
    private int[] _plan = [];
    private string[] _messages = [];
    private bool _inAir;
    private double _lastZ;
    private const double Hold = 1.18;

    public int stage { get; set; }
    public double progress { get; set; }
    public int laps { get; set; }
    public double best { get; set; } = double.PositiveInfinity;
    public double elapsed { get; set; }
    public bool clean { get; set; }
    public string notice { get; set; } = "";
    public double cooldown { get; set; }
    public double meter { get; private set; }
    public double mill_time { get; set; }
    public double water { get; private set; }
    public bool sprint { get; set; }
    public bool tagging { get; set; }
    public bool outside { get; set; }
    public int passed { get; private set; }
    public double air { get; private set; }
    public int all_jumps { get; set; }
    public Vector3[] Obstacles { get; set; } = [];
    public double retreat { get; private set; }
    public double truck_s { get; set; }
    public double truck_speed { get; set; }
    public double follow_speed { get; set; }
    public Vector2 truck_pos { get; set; }
    public Vector2 truck_dir { get; set; }
    public bool waiting { get; set; }
    public double clock { get; set; }
    public double rotor { get; private set; }
    public double spin { get; set; }
    public bool changed { get; private set; }

    // Persistent best time, completed shifts and clean lines survive retries.
    public void reset()
    {
        stage = passed = 0;
        retreat = progress = water = elapsed = clock = cooldown = air = rotor = spin = meter = _lastZ = 0;
        mill_time = -100;
        clean = true;
        sprint = tagging = outside = waiting = changed = _inAir = false;
        notice = "";
        truck_s = 47;
        truck_speed = 8;
        follow_speed = -1;
        truck_pos = along(truck_s);
        truck_dir = heading(truck_s);
    }

    public void Drop(bool jumps, double z, string label)
    {
        progress = air = 0;
        tagging = outside = clean = _inAir = false;
        sprint = jumps;
        passed = 0;
        _lastZ = z;
        cooldown = 1.8;
        notice = jumps ? "Six jumps   /   Start straight" : label;
    }

    public int target() => sprint ? 3 : stage < 3 ? _plan[stage] : 0;

    public Vector2 closest_marker(Vector2 at)
    {
        if (sprint) return _sites[3] + new Vector2(0, 35 + 57 * Min(5, passed));
        var next = _sites[target()];
        if (stage == 3 || at.DistanceTo(next) < 22) return next;
        var path = _path[stage];
        return path.SampleBaked(Min(path.GetClosestOffset(at) + 34, path.GetBakedLength()));
    }

    private void CheckJumps(Vector2 p, bool grounded, double dt)
    {
        if (passed == 6) return;
        double z = p.Y - _sites[3].Y, x = Abs(p.X - _sites[3].X), lip = 34 + 57 * passed;
        if (x < 14 && z > lip - 6 && z < lip + 28 && !grounded)
        {
            _inAir = true;
            air += dt;
        }
        if (_inAir && grounded && z > lip + 1 && z < lip + 49 && x < 16 && p.Y >= _lastZ)
        {
            _inAir = false;
            changed = true;
            if (++passed == 6)
            {
                all_jumps++;
                notice = FormattableString.Invariant($"Clean line    /    {air:F1} s in the air");
                cooldown = 4;
            }
        }
        if (z > lip + 49)
        {
            notice = "Missed a jump    /    Retry from the map";
            cooldown = 1;
        }
        _lastZ = p.Y;
    }

    public void work(Vector2 p, double speed, bool grounded, double dt)
    {
        changed = false;
        cooldown = Max(0, cooldown - dt);
        if (mill_time >= 0) water = Clamp((clock - mill_time - .56) / 5.2, 0, 1);
        if (outside) return;
        if (sprint)
        {
            CheckJumps(p, grounded, dt);
            return;
        }
        if (stage >= 3) return;
        elapsed += dt;
        meter = p.DistanceTo(_sites[target()]);
        progress = grounded && meter < 8 && speed < 2.22 ? Min(Hold, progress + dt) : 0;
        if (progress < Hold) return;
        if (stage == 0) mill_time = clock;
        notice = _messages[stage++];
        cooldown = 2.7;
        changed = true;
        progress = 0;
        if (stage < 3) meter = p.DistanceTo(_sites[target()]);
        else
        {
            laps++;
            if (clean) best = Min(best, elapsed);
        }
    }

    private bool YieldsTo(Vector2 rider, Vector2 velocity)
    {
        var gap = rider - truck_pos;
        double lead = gap.Dot(truck_dir), closing = velocity.Dot(truck_dir);
        double safe = Clamp(lead / Max(3, truck_speed - closing), 0, 1.2);
        double sideways = Abs((gap + velocity * (float)safe).Cross(truck_dir));
        return lead > -3 && lead < (closing < -2 ? 35 : 21) && sideways < 3.7;
    }

    public void Traffic(double dt, Vector2 rider, Vector2 velocity, RiderWorld? peers)
    {
        // One driver chooses when to yield. Other clients integrate until the next correction.
        waiting = follow_speed >= 0 ? follow_speed < .2 : YieldsTo(rider, velocity);
        if (follow_speed < 0 && peers != null)
        {
            for (int i = 0; !waiting && i < peers.Count; i++)
                waiting = YieldsTo(Flat(peers.PositionAt(i)), Flat(peers.VelocityAt(i)));
        }
        double want = follow_speed >= 0 ? follow_speed : waiting ? 0 : 9.2;
        truck_speed = Mathf.MoveToward(truck_speed, want, dt * (waiting ? 7.1 : 2.1));
        double advance = truck_speed * dt;
        truck_s = Mathf.PosMod(truck_s + advance, main_length);
        truck_dir = heading(truck_s);
        truck_pos = along(truck_s) + truck_dir.Orthogonal() * 1.64f;
        spin += advance;
    }

    internal static Vector2 Flat(Vector3 v) => new(v.X, v.Z);

    public void Tick(VehicleDynamics m, SandSimulation sand, double dt, RiderWorld? peers)
    {
        clock += dt;
        var p = Flat(m.Position);
        var speed = m.Velocity.Length();
        work(p, speed, m.Grounded && m.Disabled <= 0, dt);
        double distance = p.DistanceTo(new(23, 42));
        bool spooked = distance < 5.9 || distance < 22 && speed * 3.6 > 14;
        retreat = Mathf.MoveToward(retreat, spooked ? 1 : 0, dt * (spooked ? .61 : .104));
        if (!tagging) Traffic(dt, p, Flat(m.Velocity), peers);
        if (mill_time >= 0) rotor += dt * Smooth(0, 1.8, clock - mill_time) * (.72 + Min(.78, sand.Air.Length() * .08));
        if (tagging || outside) return;
        var q = p - truck_pos;
        if (q.LengthSquared() < 24)
        {
            var side = truck_dir.Orthogonal();
            var point = truck_pos + truck_dir * Clamp(q.Dot(truck_dir), -1.43f, 1.43f) + side * Clamp(q.Dot(side), -.5f, .5f);
            Block(m, sand, point, 1.02, truck_dir * (float)truck_speed);
        }
        foreach (var obstacle in Obstacles)
        {
            var at = new Vector2(obstacle.X, obstacle.Y);
            if (p.DistanceSquaredTo(at) < obstacle.Z * obstacle.Z) Block(m, sand, at, obstacle.Z, Vector2.Zero);
        }
    }

    private static void Block(VehicleDynamics m, SandSimulation sand, Vector2 point, double radius, Vector2 speed)
    {
        var p = Flat(m.Position) - point;
        double length = p.Length();
        if (length >= radius || m.Position.Y - sand.Base(m.Position.X, m.Position.Z) > 2.55) return;
        var n = length > .001 ? p.Normalized() : Vector2.Right;
        var normal = new Vector3(n.X, 0, n.Y);
        m.Position += normal * (float)Min(.65, radius - length);
        double impact = n.Dot(Flat(m.Velocity) - speed);
        if (impact >= 0) return;
        m.Velocity -= normal * 1.05f * (float)impact;
        m.Impact = Max(m.Impact, Min(1, Abs(impact) / 11));
    }
}
