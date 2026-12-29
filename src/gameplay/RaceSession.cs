using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using GArray = Godot.Collections.Array;
using FileAccess = Godot.FileAccess;

namespace Slipcrest.Gameplay;

/// <summary>Fixed-step course, timing, ghost recording and classification for one or two riders.</summary>
public partial class RaceSession : RefCounted
{
    // The values are part of saved route and best-time keys.
    private enum Mode { Free, Sprint, Climb, Style, Follow, Build, Custom, Drag, Heron }
    private const int Flags = 10, TraceHz = 12;
    private const double MaxTime = 180;
    private readonly List<Vector2> _course = new(24);
    private RaceRun[] _runs = [];
    private Mode _mode;
    private Vector2 _origin;
    private double _height, _width, _followDistance;
    private string _key = "";
    private Godot.Collections.Dictionary _records = null!;
    private RaceRun? _winner;
    private int _winnerKind;
    public double Clock { get; private set; }
    public double Limit { get; private set; }
    public bool Ended { get; private set; }
    public bool FreshBest { get; private set; }
    public bool HasGhost => _winner != null;
    public int Reward { get; private set; }
    public string Message { get; private set; } = "";
    public int GateCount => _course.Count;
    public Vector2 LastGate => _course[^1];
    private bool Ranked => _mode is Mode.Sprint or Mode.Climb or Mode.Custom or Mode.Drag or Mode.Heron;

    public void Prepare(int mode, Vector2 start, double height, double width, double limit, Vector2[] gates,
        int riders, string key, Godot.Collections.Dictionary records)
    {
        _mode = (Mode)mode;
        _origin = start;
        _height = height;
        _width = width;
        _key = key;
        _records = records;
        _course.Clear();
        _course.AddRange(gates);
        Clock = _followDistance = 0;
        Limit = limit;
        Ended = FreshBest = false;
        _winner = null;
        Reward = 0;
        Message = "";
        _runs = new RaceRun[riders];
        for (int i = 0; i < riders; i++)
            _runs[i] = new() { Last = start, Fork = _mode == Mode.Heron ? new HeronRun() : null };
    }

    public RaceRun Rider(int slot) => _runs[slot];

    public static bool Crossed(Vector2 gate, Vector2 heading, double width, Vector2 a, Vector2 b)
    {
        double d0 = (a - gate).Dot(heading), d1 = (b - gate).Dot(heading);
        if (d0 > 0 || d1 <= 0) return false;
        return a.Lerp(b, (float)(-d0 / (d1 - d0))).DistanceSquaredTo(gate) <= width * width;
    }

    private void Lead(RaceRun run, VehicleDynamics m, Vector2 at)
    {
        _followDistance += Min(2, run.Last.DistanceTo(at));
        var from = _course.Count == 0 ? _origin : _course[^1];
        if (_followDistance < 28 || from.DistanceTo(at) <= 19 || m.Disabled > 0) return;
        _course.Add(at);
        _followDistance = 0;
        if (++run.next == Flags)
        {
            run.finished = Clock;
            Limit = Clock + 15;
        }
    }

    public static double Seconds(double seconds) => Round(seconds * 1_000_000, MidpointRounding.AwayFromZero) / 1_000_000;
    private static int Points(double value) => (int)Round(value, MidpointRounding.AwayFromZero);

    private bool ForkGate(RaceRun run, HeronRun fork, VehicleDynamics m, Vector2 at, double dt)
    {
        if (!fork.Cross(at, m.Disabled <= 0, Clock, dt)) return false;
        run.next = fork.Next;
        if (run.invalid) return true;
        string key = fork.Key(_key);
        if (fork.Next == HeronRun.Count - 1 && _records.TryGetValue(key + "-split", out var prior))
        {
            fork.HasDelta = true;
            fork.SplitDelta = fork.Split - prior.AsDouble();
        }
        if (fork.Next == HeronRun.Count &&
            (!_records.TryGetValue(key, out var best) || Seconds(fork.LastPass) < Seconds(best.AsDouble())))
        {
            _records[key] = Seconds(fork.LastPass);
            _records[key + "-split"] = Seconds(fork.Split);
            fork.LineBest = true;
        }
        return true;
    }

    private void Gate(RaceRun run, VehicleDynamics m, Vector2 at, SandSimulation world, double dt)
    {
        if (_mode == Mode.Climb && m.Grounded && m.Disabled <= 0 && Abs(at.X - _origin.X) <= _width)
            run.rise = Max(run.rise, world.Height(at.X, at.Y) - _height);
        if (Ranked && Clock <= MaxTime && run.Samples.Count <= Floor(Clock * TraceHz))
            run.Samples.Add(new(m.Orientation, m.Position));
        if (run.Fork is { } fork)
        {
            if (!ForkGate(run, fork, m, at, dt) || fork.Next != HeronRun.Count) return;
            run.finished = fork.LastPass;
        }
        else
        {
            int k = run.next;
            if (k >= _course.Count || m.Disabled > 0) return;
            var gate = _course[k];
            var before = k == 0 ? _origin : _course[k - 1];
            bool passed = _mode == Mode.Follow ? at.DistanceTo(gate) <= _width :
                Crossed(gate, before.DirectionTo(gate), _width, run.Last, at);
            if (!passed || ++run.next != (_mode == Mode.Follow ? Flags : _course.Count)) return;
            run.finished = Clock;
        }
        if (!Ranked) return;
        run.trap = new Vector2(m.Velocity.X, m.Velocity.Z).Length() * 2.2369363;
        Limit = Limit == 0 ? Clock + 12 : Min(Limit, Clock + 12);
        // A ConfigFile round trip can shift a stored double by one ULP.
        // Compare both times on the same microsecond clock.
        double best = _records.TryGetValue(_key, out var value) ? value.AsDouble() : double.PositiveInfinity;
        double time = Seconds(run.finished);
        if (run.invalid || time >= Seconds(best)) return;
        _records[_key] = time;
        FreshBest = true;
        if (Clock >= MaxTime) return;
        _winner = run;
        _winnerKind = m.Kind;
    }

    public bool Tick(double dt, VehicleDynamics first, VehicleDynamics? second, SandSimulation sand)
    {
        if (Ended || _mode is Mode.Free or Mode.Build) return false;
        Clock += dt;
        _winner = null;
        bool complete = true;
        for (int i = 0; i < _runs.Length; i++)
        {
            var r = _runs[i];
            if (r.finished > 0) continue;
            var m = i == 0 ? first : second!;
            var at = new Vector2(m.Position.X, m.Position.Z);
            if (_mode == Mode.Drag && r.sixty == 0 && new Vector2(m.Velocity.X, m.Velocity.Z).Length() >= 26.8224)
                r.sixty = Clock;
            if (_mode == Mode.Style) r.Style(m, dt);
            else if (_mode == Mode.Follow && i == 0) Lead(r, m, at);
            else Gate(r, m, at, sand, dt);
            r.Last = at;
            complete &= r.finished > 0;
        }
        Ended = _mode == Mode.Style ? Clock >= Limit : (Limit > 0 && Clock >= Limit) || complete;
        if (Ended) Classify(_runs[0], _runs.Length == 2 ? _runs[1] : null);
        return Ended;
    }

    // Preserve the existing Variant array layout so earlier ghosts are readable.
    public void SaveGhost(string path)
    {
        if (_winner == null) return;
        using var file = FileAccess.Open(path, FileAccess.ModeFlags.Write);
        if (file == null) return;
        using var poses = new GArray();
        foreach (var pose in _winner.Samples) poses.Add(pose);
        using var record = new GArray { _key, _winnerKind, poses };
        file.StoreVar(record);
    }

    private void Classify(RaceRun a, RaceRun? b)
    {
        int won = 0;
        if (_mode == Mode.Follow)
        {
            int passed = b?.next ?? 0;
            Reward = passed == Flags ? 250 : 0;
            Message = Reward > 0 ? "TRAIL COMPLETE" : $"{passed} / {Flags}   FLAGS";
            return;
        }
        if (_mode == Mode.Style)
        {
            int points = Max(Points(a.score), Points(b?.score ?? 0));
            int prior = _records.TryGetValue(_key, out var best) ? best.AsInt32() : 0;
            _records[_key] = Max(points, prior);
            Reward = Min(500, (int)Ceiling(points * .12));
            Message = $"{points} PTS";
            if (b != null) won = Sign(Points(a.score) - Points(b.score));
        }
        else if (a.finished == 0 && (b == null || b.finished == 0))
        {
            Message = "TIME UP";
            if (_mode == Mode.Climb)
            {
                double height = Max(a.rise, b?.rise ?? 0);
                Message = $"{Points(height / .3048)} FT CLIMBED";
                Reward = Min(100, (int)Floor(height * 2));
                if (b != null && Abs(a.rise - b.rise) > .15) won = Sign(a.rise - b.rise);
            }
        }
        else
        {
            bool both = b != null && b.finished > 0 && a.finished > 0;
            double time = b == null || b.finished == 0 ? a.finished : a.finished > 0 ? Min(a.finished, b.finished) : b.finished;
            Message = FormattableString.Invariant($"{time:F2} S");
            if (b == null) Message = (FreshBest ? "NEW BEST   " : a.invalid ? "UNRANKED   " : "FINISH   ") + Message;
            Reward = both ? 200 : 125;
            if (b != null) won = both ? Sign(b.finished - a.finished) : a.finished > 0 ? 1 : -1;
        }
        if (b != null) Message = (won > 0 ? "P1 WINS" : won < 0 ? "P2 WINS" : "TIE") + "   /   " + Message;
    }
}
