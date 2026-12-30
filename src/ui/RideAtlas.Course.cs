using Godot;
using static Slipcrest.Runtime.AtlasInk;

namespace Slipcrest.Runtime;

public partial class RideAtlas
{
    // A race or tow gets the same field guide as free ride, built directly
    // from live gate centers. No pin or repositioning can change an attempt.
    private Vector2[][]? _courseLines;
    private Rect2 _bounds;
    private bool CourseView => _courseLines != null;

    private void OpenCourse(RideGame g)
    {
        var act = g.@event;
        var start = g.training ? g.rescue.origin : act.origin;
        _available = 0;
        _bounds = new Rect2(start, Vector2.Zero);
        void Stop(string name, Vector2 at)
        {
            _bounds = _bounds.Expand(at);
            _rows.Add(new(name, at, false));
        }
        Stop("Start", start);
        if (g.training)
        {
            var end = start + Vector2.Down * (float)g.rescue.distance;
            Stop("Tow gate", end);
            _courseLines = [[start, end]];
        }
        else
        {
            for (int i = 0; i < act.course.Length; i++)
            {
                string name = act.is_race() && i + 1 == act.course.Length ? "Finish" : $"Gate {i + 1}";
                Stop(name, act.course[i]);
            }
            _courseLines = [[start, .. act.course]];
        }
        for (int i = 0; i < g.active; i++)
            _bounds = _bounds.Expand(flat(g.riders[i].As<Machine>()));
        if (g.views.Count != 0) redraw(g);
    }

    private void DrawCourse(AtlasInk pen, RideGame g)
    {
        foreach (var (_, path) in _relief.Lines)
        {
            pen.Ui.DrawPolyline(path, Keyline, 7, true);
            pen.Ui.DrawPolyline(path, Cyan, 3, true);
        }
        pen.Label(74, 690, g.training ? "TOW RESCUE" : RideEvents.NAMES[g.@event.kind].AsString().ToUpperInvariant(), 28, Amber, true);
        pen.Label(74, 736, "Return to free ride for fast travel.", 20, Dim);
    }
}
