using Godot;
using Slipcrest.Gameplay;
using static Slipcrest.Runtime.AtlasInk;
using static System.Math;

namespace Slipcrest.Runtime;

public partial class RideAtlas
{
    private static readonly Color Shade = new(0x09141fdd);
    private static readonly Color Dull = new(0x496070ff);
    private readonly Vector2[] _preview = new Vector2[21];

    private void GuideTrail(Node2D ui, RideGame g, int i)
    {
        var run = _runs[i];
        if (run.Id < 0 && _resultTime[i] <= 0 && _target < 0) return;
        var m = g.riders[i].As<Machine>();
        if (g.tow.attached || m.bogged || g.hunt.Warns(i) || g.session is RoomRide { rally.playing: true }) return;
        if (run.Id < 0)
        {
            if (_resultTime[i] > 0)
            {
                var result = new AtlasInk(ui);
                result.Plate(33, 84, 318, 43, Shade);
                result.Label(47, 113, _results[i], 23, Paper, true, maxWidth: 290);
            }
            else if (_target >= 0)
            {
                var target = SundialTrail.All[_target];
                if (flat(m).DistanceSquaredTo(_targetReturn ? target.End : target.Start) > 24 * 24) return;
                var start = new AtlasInk(ui);
                start.Plate(33, 84, 310, 43, Shade);
                start.Label(47, 113, $"{_target + 1:00}    {target.Name.ToUpperInvariant()}    /    START", 22, Amber, true, maxWidth: 282);
            }
            return;
        }
        bool minimal = g.prefs.values[6].AsInt32() == 1;
        int y = minimal ? 28 : 83;
        var pen = new AtlasInk(ui);
        Color accent = run.Offset > 9 ? Amber : i == 0 ? Copper : Cyan;
        string title = $"{run.Id + 1:00}    {run.Road.Name.ToUpperInvariant()}";
        float left = Max(0, run.Road.Length - TrailRun.Gate - run.Covered);
        if (minimal)
        {
            pen.Label(32, y + 19, title + "     " + Duration(run.Time), 21, Paper, true, outline: 4);
            return;
        }
        pen.Plate(33, y, 310, 88, Shade);
        pen.Label(132, y + 29, title, 23, Paper, true, maxWidth: 198);
        pen.Plate(132, y + 41, 195, 4, Dull);
        float total = run.Road.Length - 2 * TrailRun.Gate;
        pen.Plate(132, y + 41, 195 * Clamp(1 - left / total, 0, 1), 4, accent);
        string label = left < 5 ? "FINISH" : run.Offset > 9 ? "REJOIN" : $"{Ceiling(left / Foot)} FT";
        pen.Label(132, y + 72, Duration(run.Time), 23, Paper, true);
        pen.Label(327, y + 72, label, 21, run.Offset > 9 ? Amber : Dim, true, 2);
        Preview(pen, run, m, new Vector2(77, y + 44), accent);
    }

    // Rider-relative plan, rotated with the chassis. The near steering
    // cue stays stable when the follow camera swings or looks backwards.
    private void Preview(AtlasInk pen, TrailRun run, Machine m, Vector2 centerPoint, Color accent)
    {
        var p = flat(m);
        var fwd = new Vector2(m.basis.Z.X, m.basis.Z.Z).Normalized();
        float range = Clamp(m.v.Length() * 3.1f, 55, 124);
        var anchor = centerPoint + new Vector2(0, 17);
        Vector2 ToMap(Vector2 world)
        {
            var d = world - p;
            var v = new Vector2(fwd.Cross(d), -fwd.Dot(d)) * (53 / range);
            return centerPoint + (anchor - centerPoint + v).LimitLength(35);
        }
        pen.Dot(centerPoint, 38, Black);
        pen.Ui.DrawArc(centerPoint, 38, 0, Mathf.Tau, 40, Dull, 1.5f, true);
        float remaining = run.Road.Length - run.Covered;
        if (remaining < range * .82f)
        {
            var junction = run.Reverse ? run.Road.Start : run.Road.End;
            var origin = ToMap(junction);
            foreach (var branch in SundialTrail.All)
            {
                if (branch == run.Road || branch.Start != junction && branch.End != junction) continue;
                var at = branch.Start == junction ? range * .43f : branch.Length - range * .43f;
                pen.Ui.DrawLine(origin, ToMap(branch.At(at)), Paper, 3, true);
            }
            pen.Dot(origin, 5, Paper);
        }
        for (int k = 0; k < _preview.Length; k++)
            _preview[k] = ToMap(run.Ahead(Mathf.Lerp(-.22f * range, Min(remaining, range), k / 20f)));
        pen.Ui.DrawPolyline(_preview, accent, 4.2f, true);
        pen.Dot(anchor, 6, Black);
        pen.Ui.DrawLine(anchor + new Vector2(-5, 4), anchor + new Vector2(0, -6), Paper, 3, true);
        pen.Ui.DrawLine(anchor + new Vector2(5, 4), anchor + new Vector2(0, -6), Paper, 3, true);
    }
}
