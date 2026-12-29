using Godot;
using Slipcrest.Gameplay;
using System.Globalization;

namespace Slipcrest.Runtime;

public partial class RideAtlas
{
    private readonly TrailBook _book = new();
    private readonly TrailRun[] _runs = [new(), new()];
    private readonly double[] _resultTime = new double[2];
    private readonly string[] _results = ["", ""];
    private double _trailSample;
    private int _dropRoad = -1;
    private bool _dropReverse;

    public int trail_count => _book.Collected;
    public int crew_count => _book.Joint;
    public int trail_id(int slot) => _runs[slot].Id;
    public int trail_best(int id, bool reverse, int model) => _book.Best(id, reverse, model);
    public bool has_sundial => _book.Personal == TrailBook.All;

    internal static int Available(RideGame g)
    {
        if (!g.session.playing) return TrailBook.All;
        if (g.session is RoomRide { rally.copper: not null }) return 0;
        int bits = 0;
        for (int i = 0; i < SundialTrail.All.Length; i++)
        {
            var bounds = SundialTrail.All[i].Bounds.Grow(TrailRun.Radius);
            if (g.inside_area(bounds.Position) && g.inside_area(bounds.End)) bits |= 1 << i;
        }
        return bits;
    }

    internal void WriteTrails(byte[] packet) => _book.Advertise(packet);
    internal void ReadTrails(RideGame g, byte[] packet) => _book.Merge(packet, Available(g));

    private void ResetTrails()
    {
        _book.StartRide();
        _trailSample = 0;
        _dropRoad = -1;
        for (int i = 0; i < _runs.Length; ++i) CancelTrail(i);
    }

    internal void CancelTrail(int slot)
    {
        _runs[slot].Reset();
        _resultTime[slot] = 0;
    }

    internal void Place(Machine m, int i, int active)
    {
        if (_dropRoad < 0)
        {
            var at = drop.AsVector2();
            var angle = CoastDrops.Heading(at);
            m.spawn(CoastDrops.Lane(at, angle, 4 * i), angle);
            return;
        }
        var trail = SundialTrail.All[_dropRoad];
        var front = _dropReverse ? -trail.Forward(trail.Length) : trail.Forward(0);
        var side = active == 2 ? (i == 0 ? 2.1f : -2.1f) : 0;
        m.spawn(drop.AsVector2() + front.Orthogonal() * side, Math.Atan2(front.X, front.Y));
    }

    private static string Duration(double seconds)
    {
        int ticks = (int)Math.Round(seconds * 100);
        return string.Create(CultureInfo.InvariantCulture, $"{ticks / 6000}:{ticks / 100 % 60:00}.{ticks % 100:00}");
    }

    internal void StepTrails(RideGame g, double dt)
    {
        _trailSample += dt;
        if (_trailSample < .05 - 1e-7) return;
        double step = _trailSample;
        _trailSample = 0;
        bool blocked = stranded != null || g.tow.attached ||
            g.session is RoomRide room && (room.rally.playing || room.rally.copper != null || room.watching != 0);
        for (int i = 0; i < g.active; i++)
        {
            var m = g.riders[i].As<Machine>();
            if (blocked || m.disabled > 0)
            {
                CancelTrail(i);
                continue;
            }
            _resultTime[i] -= step;
            var run = _runs[i];
            int previous = run.Id;
            var done = run.Sample(flat(m), new Vector2(m.v.X, m.v.Z).Length(), step);
            if (previous == -1 && run.Id >= 0 && (Available(g) & (1 << run.Id)) == 0) run.Reset();
            if (done is { } finish)
            {
                bool unlocked = has_sundial;
                bool record = _book.Record(finish, m.kind);
                string mark = !unlocked && has_sundial ? "SUNDIAL UNLOCKED" :
                    record ? "PERSONAL BEST" : "FINISH";
                _results[i] = $"{finish.Id + 1:00}   /   {Duration(finish.Seconds)}    {mark}";
                _resultTime[i] = 3.6;
                if (record && !g.save_stats()) g.notify_user("Could not save trail record");
            }
            else if (previous >= 0 && run.Id < 0)
            {
                _results[i] = $"OFF TRAIL    /    {SundialTrail.All[previous].Name.ToUpperInvariant()}";
                _resultTime[i] = 2.2;
            }
        }
    }
}
