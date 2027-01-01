using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using Slipcrest.World;
using static System.Math;

namespace Slipcrest.Simulation.Multiplayer;

public partial class InputTimeline
{
    private const double Dt = 1.0 / 120;
    private readonly Correction[] _views = [new(), new()];
    private double _elapsed, _lead;
    private Vector3 _acceleration, _previous;
    public long HostTick { get; private set; }
    public bool Presented { get; private set; }
    public Vector3 LocalShift { get => _views[0].Shift; set => _views[0].Shift = value; }

    // Offsets operate on a display pose only. Reuse storage for both
    // riders' wheel contacts across frames and restore before the next tick.
    private sealed class Correction
    {
        internal Vector3 Shift;
        internal Quaternion Turn = Quaternion.Identity;
        private Vector3 _position;
        private Quaternion _angle;
        private bool _disabled;
        private Transform3D _stored;
        private readonly Vector3[] _hits = new Vector3[4];

        internal void Decay()
        {
            float t = (float)Exp(-Dt * (12 + Min(18, Shift.Length() * 6)));
            Shift *= t;
            Turn = Quaternion.Identity.Slerp(Turn, t).Normalized();
        }

        internal void Capture(VehicleDynamics body)
        {
            _position = body.Position + Shift;
            _angle = Turn * body.Orientation.GetRotationQuaternion();
            _disabled = body.Disabled > 0;
        }

        internal void Reconcile(VehicleDynamics body, bool continuous)
        {
            var delta = _position - body.Position;
            bool smooth = continuous && delta.Length() < 6 && _disabled == (body.Disabled > 0);
            Shift = smooth ? delta : default;
            Turn = smooth ? (_angle * body.Orientation.GetRotationQuaternion().Inverse()).Normalized() : Quaternion.Identity;
        }

        internal void Present(VehicleDynamics body)
        {
            _stored = new(body.Orientation, body.Position);
            for (int i = 0; i < body.Wheels.Length; ++i)
            {
                var w = body.Wheels[i];
                _hits[i] = w.hit;
                if (w.contact) w.hit += Shift;
            }
            body.Position += Shift;
            body.Orientation = new Basis(Turn) * body.Orientation;
        }

        internal void Restore(VehicleDynamics body)
        {
            body.Position = _stored.Origin;
            body.Orientation = _stored.Basis;
            for (int i = 0; i < body.Wheels.Length; ++i) body.Wheels[i].hit = _hits[i];
        }
    }

    private static void Project(VehicleDynamics body, double dt, Vector3 extra = default)
    {
        var delta = body.Velocity * (float)dt + extra;
        body.Position += delta;
        float speed = body.Spin.Length();
        if (speed > .001)
            body.Orientation = (new Basis(body.Spin / speed, (float)(speed * dt)) * body.Orientation).Orthonormalized();
        foreach (var w in body.Wheels)
        {
            if (w.contact) w.hit += delta;
            w.angle = Mathf.Wrap(w.angle + w.speed * dt, -PI, PI);
        }
    }

    private static double Axis(byte value) => Max(-1, (sbyte)value / 127.0);

    private static void Predict(VehicleDynamics body, SandSimulation sand, WorldContacts? landscape, ReadOnlySpan<byte> input, long tick)
    {
        if (sand.Rubble is { } rubble) rubble.Tick = tick;
        Play(body, sand, landscape, input);
        sand.Rubble?.Step((float)Dt);
    }

    private static void Play(VehicleDynamics body, SandSimulation sand, WorldContacts? landscape, ReadOnlySpan<byte> input)
    {
        if (body.Disabled > 0)
        {
            Project(body, Dt);
            return;
        }
        body.ClutchPressed = (input[5] & 2) != 0 && body.Manual;
        // Preserve the last confirmed ejecta. The guest's contact stream
        // blocks any speculative changes to the shared surface.
        Span<Vector3> spray = stackalloc Vector3[4];
        var wheels = body.Wheels;
        for (int i = 0; i < wheels.Length; ++i) spray[i] = wheels[i].roost;
        body.Predicting = true;
        try
        {
            body.Tick(sand, Dt, Axis(input[0]), Axis(input[1]), Axis(input[2]), Axis(input[3]), Axis(input[4]), (input[5] & 1) != 0);
        }
        finally { body.Predicting = false; }
        landscape?.Contact(body, sand);
        for (int i = 0; i < wheels.Length; ++i)
            if (wheels[i].contact) wheels[i].roost = spray[i];
    }

    public void Step(VehicleDynamics driver, VehicleDynamics other, SandSimulation sand, WorldContacts? landscape,
        byte[] sample, bool ready)
    {
        Record(sample);
        if (!ready || _elapsed >= Limit * Dt) return;
        _elapsed += Dt;
        Predict(driver, sand, landscape, sample, Sequence);
        Project(other, Dt, _acceleration * (float)((_lead + _elapsed - .5 * Dt) * Dt));
        foreach (var view in _views) view.Decay();
    }

    internal bool Accepts(long confirmed, long tick) => confirmed <= Sequence && confirmed >= Ack && tick >= HostTick;

    public bool Capture(VehicleDynamics driver, VehicleDynamics other, long confirmed, long tick)
    {
        if (!Accepts(confirmed, tick)) return false;
        _views[0].Capture(driver);
        _views[1].Capture(other);
        _previous = other.Velocity;
        return true;
    }

    public void Reconcile(VehicleDynamics driver, VehicleDynamics other, SandSimulation sand, WorldContacts? landscape,
        long confirmed, long tick, bool continuous)
    {
        // Use the host clock, independent of packet arrival time. Limit
        // lateral acceleration so one collision cannot launch a remote rider.
        double interval = (tick - HostTick) * Dt;
        if (continuous) driver.SampleRut(interval);
        else driver.RutGauge = driver.RutDepth;
        if (!continuous || other.Parked || other.Disabled > 0 || interval > .15) _acceleration = default;
        else if (interval > 0)
        {
            var trend = (other.Velocity - _previous) / (float)interval;
            trend.Y = 0;
            _acceleration = _acceleration.Lerp(trend.LimitLength(17) * .77f, (float)(1 - Exp(-interval * 19)));
            _acceleration.Y = other.Grounded ? 0 : -9.81f;
        }

        Ack = confirmed;
        HostTick = tick;
        _elapsed = 0;
        int count = tick == 0 ? 0 : (int)Min(Sequence - Ack, Stored);
        _lead = count * Dt;
        sand.Rubble?.Return(Sequence - count, tick, (float)Dt);
        for (int j = count - 1; j >= 0; --j) Predict(driver, sand, landscape, InputAt(j), Sequence - j);
        if (_lead > 0) Project(other, _lead, _acceleration * (float)(.5 * _lead * _lead));
        _views[0].Reconcile(driver, continuous);
        _views[1].Reconcile(other, continuous);
    }

    public void Present(VehicleDynamics driver, VehicleDynamics other)
    {
        if (Presented) return;
        _views[0].Present(driver);
        _views[1].Present(other);
        Presented = true;
    }

    public void Restore(VehicleDynamics driver, VehicleDynamics other)
    {
        if (!Presented) return;
        _views[0].Restore(driver);
        _views[1].Restore(other);
        Presented = false;
    }
}
