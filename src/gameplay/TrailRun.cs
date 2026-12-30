using Godot;
using static System.Math;

namespace Slipcrest.Gameplay;

/// <summary>Timed free-ride segments. Only a continuous path from a junction
/// can arm a clock. The two timing lines sit 12 m inside the gravel, leaving
/// the junction itself open for a standing start, a turn or a rolling pass.</summary>
internal sealed class TrailRun
{
    internal const float Gate = 12, Radius = 15;
    internal readonly record struct Result(int Id, bool Reverse, double Seconds);

    internal int Id { get; private set; } = -1;
    internal bool Reverse { get; private set; }
    internal float Station { get; private set; }
    internal double Time => Id < 0 ? 0 : _clock - _left[Id]!.Value.At;
    internal float Offset { get; private set; }
    internal Trail Road => Trail.All[Id];
    internal float Covered => Reverse ? Road.Length - Station : Station;
    internal Vector2 Ahead(float distance) => Road.At(Station + (Reverse ? -distance : distance));

    // When the rider last passed the gate at the start of each track, and which end that was.
    private readonly record struct Departure(double At, bool Reverse);
    private readonly Departure?[] _left = new Departure?[Trail.All.Length];
    private double _clock;
    private Vector2 _last;
    private bool _moving;
    private float _speed;

    internal void Reset()
    {
        Id = -1;
        _moving = false;
        Array.Clear(_left);
    }

    private static double Fraction(float a, float b, float line) =>
        b <= a ? 1 : Clamp((line - a) / (b - a), 0, 1);

    // Check the gates leaving a junction. At a fork choose the closest
    // outgoing road. Joining the middle of a segment never starts a clock.
    private void Depart(Vector2 previous, Vector2 p, double dt)
    {
        bool free = Id < 0;
        float closest = 10;
        for (int i = 0; i < Trail.All.Length; i++)
        {
            var road = Trail.All[i];
            bool reverse = previous.DistanceSquaredTo(road.End) < 18 * 18;
            if (!reverse && previous.DistanceSquaredTo(road.Start) >= 18 * 18) continue;
            float lo = reverse ? road.Length - 32 : 0, hi = reverse ? road.Length : 32;
            float station = road.Project(p, lo, hi, out float offset);
            float now = reverse ? road.Length - station : station;
            if (offset >= 10 || now < Gate) continue;
            float last = road.Project(previous, lo, hi, out _);
            float before = reverse ? road.Length - last : last;
            if (before >= Gate) continue;
            _left[i] = new(_clock - dt * (1 - Fraction(before, now, Gate)), reverse);
            if (!free || offset >= closest) continue;
            (Id, Reverse, Station) = (i, reverse, station);
            Offset = closest = offset;
        }
    }

    // Tracks can share a road out of a junction for hundreds of metres. Whoever
    // turns off changes to the track that turns off there, and to the clock that
    // started at its own gate.
    private bool Fork(Vector2 p)
    {
        float covered = Covered, closest = 10;
        int from = Id;
        for (int i = 0; i < Trail.All.Length; i++)
        {
            if (i == from || _left[i] is not { } left) continue;
            var road = Trail.All[i];
            float along = left.Reverse ? road.Length - covered : covered;
            float station = road.Project(p, along - 40, along + 40, out float offset);
            if (offset >= closest) continue;
            (Id, Reverse, Station) = (i, left.Reverse, station);
            Offset = closest = offset;
        }
        return Id != from;
    }

    // At 20 Hz a 100 m/s vehicle travels 5 m between samples. Bound both
    // physical and along-road motion so a reset, network correction or
    // crossing another branch of the same road cannot skip a hairpin.
    internal Result? Sample(Vector2 p, float speed, double dt)
    {
        if (!p.IsFinite() || !float.IsFinite(speed) || !(dt > 0 && dt <= .125))
        {
            Reset();
            return null;
        }
        var previous = _last;
        float reach = (float)(Min(115, Max(_speed, speed) + 6) * dt) + .55f;
        bool continuous = _moving && p.DistanceSquaredTo(previous) <= reach * reach;
        _last = p;
        _speed = speed;
        _moving = true;
        _clock += dt;
        if (!continuous)
        {
            Id = -1;
            Array.Clear(_left);
            return null;
        }
        bool riding = Id >= 0;
        Depart(previous, p, dt);
        if (!riding) return null;
        float before = Covered;
        float at = Road.Project(p, Station - 24, Station + 24, out float distance);
        if (distance > Radius || Abs(at - Station) > reach * 2 + 2)
        {
            if (!Fork(p)) Id = -1;
            return null;
        }
        Station = at;
        Offset = distance;
        if (Covered < 3)
        {
            Id = -1;
            return null;
        }
        float line = Road.Length - Gate;
        if (Covered < line) return null;
        var finish = new Result(Id, Reverse, Time - dt * (1 - Fraction(before, Covered, line)));
        Id = -1;
        return finish;
    }
}
