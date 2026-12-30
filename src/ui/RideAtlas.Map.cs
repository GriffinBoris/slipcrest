using Godot;
using Slipcrest.Gameplay;

namespace Slipcrest.Runtime;

public partial class RideAtlas
{
    // Metres across the frame that show the island from shore to shore.
    private const double Whole = 7600;
    private readonly ReliefMap _relief = new();
    private int _available, _target = -1;
    private bool _targetReturn;
    private int _placeZoom, _trailZoom;
    public bool trails { get; private set; }
    public int road { get; private set; }
    public bool returning { get; private set; }
    private Trail Selection => Trail.All[road];
    private Vector2 Entry => returning ? Selection.End : Selection.Start;

    private void OpenChart(RideGame g)
    {
        _available = Available(g);
        trails = false;
        _placeZoom = _trailZoom = 0;
        if (_available == 0) return;
        if (_runs[0].Id >= 0)
        {
            road = _runs[0].Id;
            returning = _runs[0].Reverse;
        }
        else if (_target >= 0)
        {
            road = _target;
            returning = _targetReturn;
        }
        else if (_dropRoad >= 0)
        {
            road = _dropRoad;
            returning = _dropReverse;
        }
        if (!Listed(road)) NextRoad(1);
    }

    private bool Listed(int i) => (_available & (1 << i)) != 0;

    private void NextRoad(int step)
    {
        if (_available == 0) return;
        do road = Mathf.PosMod(road + step, TrailBook.Count);
        while (!Listed(road));
    }

    private static double OverviewSpan(Vector2 at) =>
        Math.Max(7800, Math.Max(Math.Abs(at.X) * 2.2, Math.Abs(at.Y + 260) * 2.8));

    public void redraw(RideGame g)
    {
        if (CourseView)
        {
            var extent = _bounds.Size;
            double overview = Math.Max(145, Math.Max(extent.X * 1.35, extent.Y * 1.72));
            center = zoom == 0 ? _bounds.GetCenter() : _rows[index].At;
            span = zoom switch { 0 => overview, 1 => 110, _ => Math.Max(overview, 2800) };
        }
        else if (trails)
        {
            var bounds = Selection.Bounds;
            center = zoom switch { 0 => Vector2.Zero, 1 => bounds.GetCenter(), _ => Entry };
            span = zoom switch
            {
                0 => Whole,
                1 => Math.Max(565, Math.Max(bounds.Size.X * 1.38, bounds.Size.Y * 1.85)),
                _ => 385
            };
        }
        else
        {
            var target = _rows[index].At;
            center = zoom == 0 ? Vector2.Zero : target;
            span = zoom switch
            {
                0 => OverviewSpan(target),
                1 => 2450,
                _ => 650
            };
        }
        // Fit every start on one sheet. Moving the highlight changes only
        // the cursor and camera, even if the survey is still in flight.
        if (choosing)
            foreach (var row in _rows)
                if (row.Travel) span = Math.Max(span, OverviewSpan(row.At));
        if (g.demo || g.views.Count == 0) chart = _relief.Draw(g.sand.field, center, (float)span, _courseLines);
        else _relief.Request(this, g.sand.field, center, (float)span, _courseLines);
        if (trails) _relief.Profile(g.sand.field, Selection, returning);
    }

    public void press(RideGame g, string cmd)
    {
        if (cmd is "pause" or "back")
        {
            open = false;
            return;
        }
        if (cmd is "next_tab" or "prev_tab")
        {
            if (_available == 0) return;
            if (trails) _trailZoom = zoom;
            else _placeZoom = zoom;
            trails = !trails;
            zoom = trails ? _trailZoom : _placeZoom;
        }
        else if (cmd is "left" or "right")
        {
            zoom = Mathf.PosMod(zoom + (cmd == "right" ? 1 : -1), 3);
        }
        else if (cmd is "up" or "down")
        {
            int step = cmd == "down" ? 1 : -1;
            if (trails) NextRoad(step);
            else index = Mathf.PosMod(index + step, _rows.Count);
        }
        else if (cmd == "reset" && trails) returning = !returning;
        else if (CourseView && cmd == "ok") zoom = zoom == 1 ? 0 : 1;
        else if (cmd is "ok" or "cam")
        {
            var row = _rows[index];
            var goal = trails ? Entry : row.At;
            string title = trails ? $"{road + 1:00}    {Selection.Name}" : row.Name;
            if (cmd == "ok")
            {
                has_pin = trails || index != 0;
                pin = goal;
                _target = trails ? road : -1;
                _targetReturn = returning;
                g.resume();
                g.notify_user(has_pin ? (g.session is RoomRide ? "Shared pin   /   " : "Route   /   ") + title : "Waypoint cleared");
            }
            else if (TravelAvailable(g))
            {
                if (local(g)) Travel(g, goal);
                else
                {
                    if (!((RoomRide)g.session).TravelTo(g, goal)) return;
                    has_pin = false;
                    _target = -1;
                    g.resume();
                }
                g.notify_user(title);
            }
            return;
        }
        else return;
        if (g.views.Count != 0) redraw(g);
    }

    private bool TravelAvailable(RideGame g)
    {
        if (CourseView || stranded != null || (!trails && !_rows[index].Travel)) return false;
        if (local(g)) return true;
        return !trails && !g.tow.attached && g.session is RoomRide { CanTravel: true };
    }

    private void Travel(RideGame g, Vector2 point)
    {
        g.tow.release();
        g.replay.reset();
        g.area_center = point;
        g.markers.Clear();
        Drop = point;
        _dropRoad = _target = trails ? road : -1;
        _dropReverse = _targetReturn = returning;
        for (int i = 0; i < g.active; i++)
        {
            CancelTrail(i);
            Place(g.riders[i].As<Machine>(), i, g.active);
            g.hunt.reset(i);
            g.clear_fall(i);
            if (g.cameras.Count != 0) g.cameras[i].As<Camera.ChaseCamera>().initialized = false;
        }
        has_pin = false;
        g.resume();
    }
}
