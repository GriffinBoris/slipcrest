using Godot;
using Slipcrest.Gameplay;

namespace Slipcrest.Runtime;

public partial class RideAtlas
{
    private readonly ReliefMap _relief = new();
    private int _available, _target = -1;
    private bool _targetReturn;
    private int _placeZoom, _trailZoom;
    public bool trails { get; private set; }
    public int road { get; private set; }
    public bool returning { get; private set; }
    private SundialTrail Selection => SundialTrail.All[road];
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

    public void redraw(RideGame g)
    {
        if (CourseView)
        {
            var extent = _bounds.Size;
            double overview = Math.Max(145, Math.Max(extent.X * 1.35, extent.Y * 1.72));
            center = zoom == 0 ? _bounds.GetCenter() : rows[index].AsGodotArray()[1].AsVector2();
            span = zoom switch { 0 => overview, 1 => 110, _ => Math.Max(overview, 2800) };
        }
        else if (trails)
        {
            var bounds = Selection.Bounds;
            center = zoom switch { 0 => new Vector2(-100, 300), 1 => bounds.GetCenter(), _ => Entry };
            span = zoom switch
            {
                0 => 4300,
                1 => Math.Max(565, Math.Max(bounds.Size.X * 1.38, bounds.Size.Y * 1.85)),
                _ => 385
            };
        }
        else
        {
            center = rows[index].AsGodotArray()[1].AsVector2();
            // Frame the waterline in the opening survey. Selecting a place
            // reveals its approach. Region covers all named drops.
            span = zoom switch
            {
                0 when index == 0 => Math.Clamp(2.8 * (center.Y + 3150), 2400, 30000),
                0 => 2400,
                1 => 650,
                _ => 25000
            };
            if (zoom == 2)
            {
                var region = new Vector2(3500, 2200);
                var offset = (center - region).Abs();
                span = Math.Max(span, Math.Max(2.3 * offset.X, 3 * offset.Y));
                center = region;
            }
        }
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
            else index = Mathf.PosMod(index + step, rows.Count);
        }
        else if (cmd == "reset" && trails) returning = !returning;
        else if (CourseView && cmd == "ok") zoom = zoom == 1 ? 0 : 1;
        else if (cmd is "ok" or "cam")
        {
            var row = rows[index].AsGodotArray();
            var goal = trails ? Entry : row[1].AsVector2();
            string title = trails ? $"{road + 1:00}    {Selection.Name}" : row[0].AsString();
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
        if (CourseView || stranded != null || (!trails && !rows[index].AsGodotArray()[2].AsBool())) return false;
        if (local(g)) return true;
        return !trails && !g.tow.attached && g.session is RoomRide { CanTravel: true };
    }

    private void Travel(RideGame g, Vector2 point)
    {
        g.tow.release();
        g.replay.reset();
        g.area_center = point;
        g.markers.Clear();
        drop = point;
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
