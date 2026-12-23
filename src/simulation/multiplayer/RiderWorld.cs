using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Multiplayer;

/// <summary>
/// Fixed-capacity ECS for remote riders. The relay ID is the entity key.
/// Poses are received at 30 Hz. Motion and orientation advance at the
/// simulation rate, without retaining a node, machine or peer across rooms.
/// </summary>
public partial class RiderWorld : RefCounted
{
    private const int Capacity = 10;
    private readonly record struct Observation(Transform3D Pose, long Time, double Jitter);
    private readonly record struct Motion(Vector3 Velocity, Vector3 Spin, bool Airborne);
    private readonly int[] _entities = new int[Capacity];
    private readonly Observation[] _network = new Observation[Capacity];
    private readonly Motion[] _motion = new Motion[Capacity];
    private readonly Transform3D[] _pose = new Transform3D[Capacity];
    public int Count { get; private set; }

    // At most nine peers. A packed prefix also preserves a stable iteration
    // order when a player leaves and their old identifier is later reused.
    internal Vector3 PositionAt(int index) => _pose[index].Origin;
    internal Vector3 VelocityAt(int index) => _motion[index].Velocity;

    private int Slot(int id) => Array.IndexOf(_entities, id, 0, Count);
    public void Clear() => Count = 0;

    public void Remove(int id)
    {
        int i = Slot(id);
        if (i < 0) return;
        --Count;
        for (; i < Count; ++i)
        {
            _entities[i] = _entities[i + 1];
            _network[i] = _network[i + 1];
            _motion[i] = _motion[i + 1];
            _pose[i] = _pose[i + 1];
        }
    }

    public bool Receive(int id, long now, Transform3D observation, bool continuous)
    {
        int i = Slot(id);
        if (i < 0)
        {
            if (Count >= Capacity) return false;
            i = Count++;
            _entities[i] = id;
            continuous = false;
        }
        var old = _network[i];
        double delta = (now - old.Time) * .001;
        double jitter = continuous && old.Time > 0 && delta >= 0 && delta < .5
            ? Mix(old.Jitter, Min(.095, Abs(delta - 1.0 / 30)), .14) : 0;
        if (!continuous)
        {
            _pose[i] = observation;
            _motion[i] = default;
        }
        _network[i] = new(observation, now, jitter);
        return true;
    }

    // Tows and collisions may have changed the predicted body since the last
    // tick. Keep these impulses separate from the last network observation.
    public void Sync(int id, Transform3D current, Vector3 velocity, Vector3 spin, bool flying)
    {
        int i = Slot(id);
        if (i < 0) return;
        _pose[i] = current;
        _motion[i] = new(velocity, spin, flying);
    }

    public void Step(long now, double dt)
    {
        if (dt <= 0) return;
        for (int i = 0; i < Count; i++)
        {
            ref readonly var sample = ref _network[i];
            ref readonly var motion = ref _motion[i];
            double age = Max(0, now - sample.Time) * .001;
            AdvancePosition(ref _pose[i].Origin, motion.Velocity, sample, age, dt);
            AdvanceRotation(ref _pose[i].Basis, motion, sample.Pose.Basis, age, dt);
        }
    }

    private static void AdvancePosition(ref Vector3 position, Vector3 velocity,
        in Observation sample, double age, double dt)
    {
        double jitter = Smooth(.006, .046, sample.Jitter);
        double horizon = .095 + .030 * jitter;
        double weight = Exp(-Max(0, age - horizon) / .045);
        double lead = Min(age, horizon) + .045 * (1 - weight);
        position += velocity * (float)weight * (float)dt;
        position = position.Lerp(sample.Pose.Origin + velocity * (float)lead,
            (float)(1 - Exp(-dt * Mix(15, 9, jitter))));
    }

    private static void AdvanceRotation(ref Basis basis, in Motion motion, Basis target, double age, double dt)
    {
        if (motion.Airborne && motion.Spin.LengthSquared() > .001)
        {
            var rate = motion.Spin.LimitLength(7);
            target = target.Rotated(rate.Normalized(), (float)(rate.Length() * Min(age, .067)));
        }
        basis = basis.Slerp(target, (float)(1 - Exp(-dt * 21))).Orthonormalized();
    }

    public Transform3D Pose(int id, Transform3D fallback)
    {
        int slot = Slot(id);
        return slot < 0 ? fallback : _pose[slot];
    }
}
