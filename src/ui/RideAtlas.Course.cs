using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Gameplay;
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
            rows.Add(new GArray { name, at, false });
        }
        Stop("Start", start);
        if (g.training)
        {
            var end = start + Vector2.Down * (float)g.rescue.distance;
            Stop("Tow gate", end);
            _courseLines = [[start, end]];
        }
        else if (act.kind == RideEvents.HERON)
        {
            var ford = HeronRun.MainLine();
            var bank = new Vector2[HeronRun.Count];
            for (int i = 0; i < bank.Length; i++)
            {
                bank[i] = HeronRun.Gate(i, HeronRun.Bank);
                if (i == bank.Length - 1) break;
                Stop($"Ford gate {i + 1}", ford[i]);
                Stop($"Bank gate {i + 1}", bank[i]);
            }
            Stop("Finish", HeronRun.Finish);
            _courseLines = [[start, .. ford], [start, .. bank]];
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
        foreach (var (id, path) in _relief.Lines)
        {
            pen.Ui.DrawPolyline(path, Keyline, 7, true);
            pen.Ui.DrawPolyline(path, id == 0 ? Cyan : Copper, 3, true);
        }
        pen.Label(74, 690, g.training ? "TOW RESCUE" : RideEvents.NAMES[g.@event.kind].AsString().ToUpperInvariant(), 28, Amber, true);
        if (!g.training && g.@event.kind == RideEvents.HERON)
        {
            pen.Label(74, 733, "FORD", 24, Cyan, true);
            pen.Label(164, 733, "BANK", 24, Copper, true);
            pen.Label(74, 772, "Stay on your line through all three gates.", 19, Dim);
        }
        else pen.Label(74, 736, "Return to free ride for fast travel.", 20, Dim);
    }
}
