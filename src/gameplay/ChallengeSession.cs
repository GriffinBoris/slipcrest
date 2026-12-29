using Godot;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using GDictionary = Godot.Collections.Dictionary;

namespace Slipcrest.Gameplay;

/// <summary>Fixed-step rules for room challenges. The organizer owns tags and the finish signal.</summary>
public partial class ChallengeSession : RefCounted
{
    // Values are wire IDs. Keep them in the same order as the mode picker.
    private enum Mode { Climb, Drag, Jump, Crown, Rescue, Tag, Infection, Convoy, Stunt, Course, Moto, Heron }
    private enum Stage { Free, Open, Countdown, Live, Results }
    private const int Capacity = 10;
    private readonly int[] _seen = new int[Capacity];
    private readonly double[] _age = new double[Capacity];
    private int _tracked;
    private double _syncAge;
    private bool _logged;
    private Mode _mode;
    private Stage _stage;
    public int Kind { get => (int)_mode; set => _mode = (Mode)value; }
    public int Phase { get => (int)_stage; set => _stage = (Stage)value; }
    public GDictionary Roster { get; } = new();
    public GDictionary Trap { get; } = new();
    public double Elapsed { get; set; }
    public double Score { get; set; }
    public double TrapMph { get; private set; }
    public bool Race => _mode is Mode.Climb or Mode.Drag or Mode.Rescue or Mode.Course or Mode.Moto or Mode.Heron;
    public double Duration => Race ? 150 : 60;
    public bool Closed { get; private set; }
    public bool LostOwner { get; private set; }
    public bool Credit { get; private set; }
    public BasinCircuit Circuit { get; } = new();
    public HeronRun Fork { get; } = new();
    public Vector2[] Gates { get; set; } = [];
    public int Next { get; private set; }
    private double _wheelie, _air, _rotation, _flightTime;
    private Vector2 _launch;
    private bool _flight, _crossed;

    public void Reset(bool rematch)
    {
        if (!rematch) Gates = [];
        Fork.Reset(HeronRun.Start);
        Owner = 0;
        Playing = Marking = false;
        _stage = Stage.Free;
        _tracked = _count = Carrier = Next = 0;
        Roster.Clear();
        Trap.Clear();
        Sick.Clear();
        Grace = _air = _wheelie = _rotation = _flightTime = _syncAge = 0;
        Elapsed = Score = TrapMph = 0;
        _crossed = _flight = _logged = Closed = LostOwner = Credit = false;
    }

    // Packed arrays cross the language boundary by value. Author gates here
    // so an append or undo can never modify a temporary copy.
    public void AddGate(Vector2 point)
    {
        if (Gates.Length < MaxGates && point.IsFinite()) Gates = [.. Gates, point];
    }

    public void UndoGate()
    {
        if (Gates.Length > 0) Gates = Gates[..^1];
    }

    public void Withdraw(int id)
    {
        Roster.Remove(id);
        _flight = false;
    }

    public void Seen(int id)
    {
        int slot = Array.IndexOf(_seen, id, 0, _tracked);
        if (slot < 0)
        {
            if (_tracked == Capacity) return;
            slot = _tracked++;
            _seen[slot] = id;
        }
        _age[slot] = 0;
    }

    public bool Advance(double dt, int owner, int me, bool playing, GDictionary seats)
    {
        _syncAge += dt;
        Credit = false;
        LostOwner = !seats.ContainsKey(owner) || (me != owner && _syncAge > 4);
        Closed = LostOwner;
        if (Closed) return false;
        for (int i = _tracked - 1; i >= 0; --i)
        {
            int id = _seen[i];
            _age[i] += dt;
            if (_age[i] <= 4 && seats.ContainsKey(id)) continue;
            Roster.Remove(id);
            Trap.Remove(id);
            Sick.Remove(id);
            _seen[i] = _seen[--_tracked];
            _age[i] = _age[_tracked];
        }
        Elapsed += dt;
        if (_stage == Stage.Results)
        {
            Credit = !_logged && playing && (!Race || Score > 0);
            _logged |= Credit;
            Closed = Elapsed > Duration + 25;
            return false;
        }
        if (_stage == Stage.Open)
        {
            Closed = Elapsed > 120;
            return false;
        }
        if (Elapsed < 0) return false;
        _stage = Stage.Live;
        return true;
    }

    public void CompleteTick(int me, int owner, bool scored)
    {
        if (scored)
        {
            Roster[me] = Score;
            Trap[me] = (int)Round(TrapMph, MidpointRounding.AwayFromZero);
        }
        if (me != owner) return;
        if (Elapsed < Duration)
        {
            if (!Race || Roster.Count == 0) return;
            foreach (var pair in Roster)
                if (pair.Value.AsDouble() <= 0) return;
        }
        _stage = Stage.Results;
        Elapsed = Duration;
    }

    public void ScoreTick(VehicleDynamics m, int me, int owner, double dt, Vector2 start, Vector2 goal, bool towing)
    {
        if (_mode == Mode.Heron)
        {
            if (Score <= 0 && Fork.Cross(new(m.Position.X, m.Position.Z), m.Disabled <= 0, Elapsed, dt)
                && Fork.Next == HeronRun.Count) Score = Fork.LastPass;
            return;
        }
        if (m.Disabled > 0)
        {
            _flight = false;
            _air = _wheelie = _rotation = 0;
            return;
        }
        var at = new Vector2(m.Position.X, m.Position.Z);
        switch (_mode)
        {
            case Mode.Moto:
                if (!Circuit.done && Circuit.Advance(at, dt, true) && Circuit.done) Score = Circuit.elapsed;
                return;
            case Mode.Jump:
                if (!_flight && !m.Grounded)
                {
                    _launch = at;
                    _flight = true;
                    _flightTime = 0;
                }
                if (_flight && !m.Grounded) _flightTime += dt;
                else if (_flight)
                {
                    if (_flightTime >= .26) Score = Max(Score, _launch.DistanceTo(at));
                    _flight = false;
                }
                return;
            case Mode.Crown:
                if (m.Grounded && at.DistanceTo(goal) <= 13 && !Contested(me, goal)) Score += dt;
                return;
            case Mode.Tag:
            case Mode.Infection:
                if (Carrier != 0 && !Infected(me)) Score += dt;
                return;
            case Mode.Convoy:
                if (Escorting(me, owner)) Score += dt;
                return;
            case Mode.Stunt:
                Stunt(m, dt);
                return;
            case Mode.Course when Next < Gates.Length:
                if (at.DistanceTo(Gates[Next]) < 13) Next++;
                return;
        }
        if (Score > 0) return;
        bool course = _mode == Mode.Course;
        var normal = (goal - (course && Gates.Length > 0 ? Gates[^1] : start)).Normalized();
        var relative = at - goal;
        bool before = _crossed;
        _crossed = relative.Dot(normal) >= 0;
        if (before || !_crossed || Abs(relative.Cross(normal)) > (course ? 13 : 37)) return;
        if (_mode == Mode.Rescue && !towing) return;
        TrapMph = m.Velocity.Length() * 3.6 * .621371192;
        Score = Max(.001, Elapsed);
    }

    private void Stunt(VehicleDynamics m, double dt)
    {
        if (!m.Grounded)
        {
            _air += dt;
            _rotation += dt * m.Spin.Length();
            _wheelie = 0;
            return;
        }
        if (_air > .22) Score += 45 * _air + 75 * Floor(_rotation / 5.7);
        _air = _rotation = 0;
        _wheelie = m.Orientation.Z.Y > .32 && m.Velocity.Length() > 3 ? _wheelie + dt : 0;
        Score = Min(4095, Score + dt * (15 * Min(1, Abs(m.DriftAngle())) + (_wheelie > .24 ? 14 : 0)));
    }
}
