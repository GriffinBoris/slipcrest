using Godot;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Terrain;
using static Slipcrest.Runtime.AtlasInk;
using static System.FormattableString;

namespace Slipcrest.Runtime;

public partial class RideAtlas
{
    private static readonly Color Keyline = new(0x081018dc);
    private static readonly Color Trace = new(0xebe8cde8);
    private static readonly Color Open = new(0xf8ebc9ff);
    private readonly Vector2[] _arrow = new Vector2[4];
    private readonly List<Rect2> _taken = [];

    // Name the places in list order, wherever a name fits beside its marker
    // without covering another marker, a name or the map furniture.
    private void PlaceNames(AtlasInk pen, Rect2 frame)
    {
        // The start map is drawn smaller, so its names are set larger.
        int size = choosing ? 25 : 19, line = size + 1;
        _taken.Clear();
        _taken.Add(new(607, 97, 44, 70));
        _taken.Add(new(607, 731, 260, 52));
        if (span > 4000) _taken.Add(new(940, 80, 220, 60));
        for (int i = 0; i < _rows.Count; i++)
        {
            var at = project(_rows[i].At);
            float r = i == 0 ? 17 : 9;
            if (frame.HasPoint(at)) _taken.Add(new(at.X - r, at.Y - r, 2 * r, 2 * r));
        }
        bool Free(Rect2 box)
        {
            if (!frame.Grow(-8).Encloses(box)) return false;
            foreach (var other in _taken)
                if (other.Intersects(box)) return false;
            return true;
        }
        for (int pass = 0; pass < 2; pass++)
        {
            for (int i = 1; i < _rows.Count; i++)
            {
                // The chosen place comes first. Salvage stays unnamed.
                var row = _rows[i];
                if ((i == index) != (pass == 0) || i != index && !row.Travel) continue;
                var place = row.At;
                var at = project(place);
                if (!frame.Grow(-12).HasPoint(at)) continue;
                string name = row.Name.ToUpperInvariant();
                float w = pen.Width(name, size) + 8, gap = i == index || at.DistanceSquaredTo(project(_rows[0].At)) < 24 * 24 ? 26 : 12;
                ReadOnlySpan<Vector2> spots = [new(at.X + gap, at.Y - line * .5f), new(at.X - gap - w, at.Y - line * .5f),
                    new(at.X - w * .5f, at.Y - gap - line), new(at.X - w * .5f, at.Y + gap)];
                foreach (var spot in spots)
                {
                    var box = new Rect2(spot, w, line);
                    if (!Free(box)) continue;
                    _taken.Add(box);
                    pen.Label(spot.X + 4, spot.Y + line - 3, name, size, i == index ? Amber : Paper, true, outline: 5);
                    break;
                }
            }
        }
        foreach (var (name, center, radius) in Plateaus)
        {
            if (span > 4000 && radius < 300) continue;
            var at = project(center);
            string title = name.ToUpperInvariant();
            float w = pen.Width(title, size) + 8;
            var box = new Rect2(at.X - w * .5f, at.Y - line * .5f, w, line);
            if (!Free(box)) continue;
            _taken.Add(box);
            pen.Label(at.X, at.Y + 7, title, size, Amber, true, 1, 5);
        }
    }

    private void Arrow(AtlasInk pen, Vector2 at, Vector2 forward, Color color)
    {
        if (!ReliefMap.Frame.Grow(-17).HasPoint(at)) return;
        var right = forward.Orthogonal();
        _arrow[0] = at + 12 * forward;
        _arrow[1] = at - 9 * forward + 8 * right;
        _arrow[2] = at - 5 * forward;
        _arrow[3] = at - 9 * forward - 8 * right;
        pen.Dot(at, 15, Black);
        pen.Ui.DrawColoredPolygon(_arrow, color);
    }

    // The dust of the storm, from its bowed wall to its tail.
    private void DrawStorm(Node2D ui, Rect2 frame, StormFront storm)
    {
        Vector2[] box = [frame.Position, new(frame.End.X, frame.Position.Y), frame.End, new(frame.Position.X, frame.End.Y)];
        const int Steps = 16;
        var dust = new Vector2[2 * Steps + 2];
        for (int i = 0; i <= Steps; i++)
        {
            double aside = storm.Width * .85 * (2.0 * i / Steps - 1);
            dust[i] = project(storm.Point(aside, 0));
            dust[^(i + 1)] = project(storm.Point(aside, Math.Clamp(storm.Front - storm.Birth, 1, 900)));
        }
        var wall = dust[..(Steps + 1)];
        foreach (var part in Geometry2D.IntersectPolygons(dust, box))
            if (part.Length > 2) ui.DrawColoredPolygon(part, new Color(0xd9a466a0));
        foreach (var line in Geometry2D.IntersectPolylineWithPolygon(wall, box))
            ui.DrawPolyline(line, AtlasInk.Amber, 3, true);
    }

    private void DrawRelief(AtlasInk pen, RideGame g)
    {
        var frame = ReliefMap.Frame;
        var ui = pen.Ui;
        var player = g.riders[0].As<Machine>();
        string title = trails ? $"{road + 1:00}    /    {Selection.Name.ToUpperInvariant()}" :
            _rows[index].Name.ToUpperInvariant();
        if (!choosing) pen.Label(590, 61, title, 30, Paper, true, maxWidth: 545);
        string scale = trails ? zoom switch { 0 => "CANYON", 1 => "ROUTE", _ => "TRAILHEAD" }
            : zoom switch { 0 => "OVERVIEW", 1 => "AREA", _ => "DETAIL" };
        if (!choosing) pen.Label(1510, 59, Invariant($"{scale}     /     {span / Mile:F2} MI ACROSS"), 19, Dim, align: 2);
        if (chart == null && !choosing) return;
        if (chart != null)
        {
            float alpha = 1;
            if (choosing && !g.demo)
            {
                ulong now = Time.GetTicksMsec();
                if (_chartStart == 0) _chartStart = now;
                alpha = Math.Min(1, (now - _chartStart) / 160f);
            }
            ui.DrawTextureRect(chart, frame, false, new Color(1, 1, 1, alpha));
        }
        var grid = new Color(0xd8d1a724);
        for (int i = 1; i < 8; i++)
        {
            pen.Plate(590 + i * 115, 80, 1, 720, grid);
            pen.Plate(590, 80 + i * 90, 920, 1, grid);
        }

        if (g.sand.soil.Front.Live) DrawStorm(ui, frame, g.sand.soil.Front);
        if (CourseView) DrawCourse(pen, g);
        else if (chart != null)
        {
            foreach (var (id, path) in _relief.Lines)
                if (Listed(id)) ui.DrawPolyline(path, Keyline, trails ? 6 : 4, true);
            foreach (var (id, path) in _relief.Lines)
            {
                if (!Listed(id)) continue;
                var ink = (_book.Personal & (1 << id)) != 0 ? Cyan : Trace;
                ui.DrawPolyline(path, ink, trails ? 2.8f : 1.7f, true);
            }
        }
        if (trails)
        {
            foreach (var (id, path) in _relief.Lines)
            {
                if (id != road) continue;
                ui.DrawPolyline(path, Keyline, 9, true);
                ui.DrawPolyline(path, Copper, 6, true);
                ui.DrawPolyline(path, Amber, 1.35f, true);
            }
            for (int i = 0; i < SundialTrail.All.Length; i++)
            {
                if (!Listed(i)) continue;
                var line = SundialTrail.All[i];
                var at = project(line.At(line.Length * .5f));
                if (!frame.Grow(-20).HasPoint(at)) continue;
                pen.Dot(at, 18, Keyline);
                pen.Dot(at, 15, i == road ? Copper : (_book.Personal & (1 << i)) != 0 ? Cyan : Open);
                pen.Label(at.X, at.Y + 6, $"{i + 1:00}", 18, Black, true, 1);
            }
            var end = project(returning ? Selection.Start : Selection.End);
            if (frame.Grow(-12).HasPoint(end))
            {
                pen.Dot(end, 11, Keyline);
                pen.Dot(end, 8, Copper);
                pen.Dot(end, 3, Black);
            }
        }
        else
        {
            for (int i = 1; i < _rows.Count; i++)
            {
                var row = _rows[i];
                var pos = project(row.At);
                if (!frame.Grow(-12).HasPoint(pos)) continue;
                pen.Dot(pos, 8, Black);
                pen.Dot(pos, 5, row.Travel ? Paper : Amber);
            }
            var cursor = project(_rows[index].At);
            if (frame.Grow(-24).HasPoint(cursor))
            {
                ui.DrawArc(cursor, 22, 0, Mathf.Tau, 48, Black, 6, true);
                ui.DrawArc(cursor, 22, 0, Mathf.Tau, 48, Amber, 3, true);
            }
            if (!CourseView) PlaceNames(pen, frame);
        }

        if (!trails && span > 4000)
        {
            // The shoreline runs the width of the survey, so its name stays
            // in the middle of the sheet.
            var coast = project(new Vector2(0, -2940));
            if (frame.Grow(-28).HasPoint(coast))
                pen.Label(coast.X, coast.Y, "KESTREL COAST", 22, Cyan, true, 1, 4);
        }

        if (g.session is RoomRide room)
        {
            foreach (var peer in room.peers)
            {
                var model = peer.Value.As<RoomRider>().model;
                if (model == null) continue;
                var remote = project(flat(model));
                if (!frame.Grow(-12).HasPoint(remote)) continue;
                pen.Dot(remote, 8, Black);
                pen.Dot(remote, 5, Amber);
            }
        }
        if (g.session.playing && g.session is not RoomRide && g.session.remote is Machine partner)
        {
            var pos = project(flat(partner));
            Arrow(pen, pos, new Vector2(partner.basis.Z.X, partner.basis.Z.Z).Normalized(), Amber);
        }
        for (int i = g.active - 1; i >= 0; i--)
        {
            var m = i == 0 ? player : g.riders[i].As<Machine>();
            if (trails && project(flat(m)).DistanceTo(project(Entry)) < 32) continue;
            Arrow(pen, project(flat(m)), new Vector2(m.basis.Z.X, m.basis.Z.Z).Normalized(), i == 0 ? Cyan : Amber);
        }
        if (has_pin)
        {
            var waypoint = project(pin);
            if (frame.Grow(-12).HasPoint(waypoint)) ui.DrawArc(waypoint, 10, 0, Mathf.Tau, 24, Amber, 3, true);
        }
        if (trails)
        {
            var pos = project(Entry);
            Arrow(pen, pos, returning ? -Selection.Forward(Selection.Length) : Selection.Forward(0), Cyan);
            if (frame.Grow(-40).HasPoint(pos))
            {
                float x = Mathf.Clamp(pos.X, 637, 1463);
                float y = pos.Y > 143 ? pos.Y - 50 : pos.Y + 20;
                pen.Plate(x - 36, y, 72, 25, Black);
                pen.Label(x, y + 19, "START", 18, Cyan, true, 1);
            }
        }
        pen.Plate(607, 97, 44, 70, Keyline);
        pen.Label(629, 122, "N", 22, Paper, true, 1);
        pen.Ui.DrawLine(new(629, 134), new(620, 154), Paper, 4, true);
        pen.Ui.DrawLine(new(629, 134), new(638, 154), Copper, 4, true);
        float feet = (float)span / Foot;
        int unit = feet switch { < 2000 => 200, < 4200 => 500, < 9000 => 1000, < 18000 => 2000, _ => 5280 };
        float length = 920 * unit / feet;
        pen.Plate(607, 731, length + 34, 52, Keyline);
        pen.Label(624, 756, unit == 5280 ? "1 MI" : $"{unit} FT", 18, Paper);
        pen.Plate(624, 768, length, 3, Paper);
        for (int i = 0; i <= 2; i++) pen.Plate(624 + i * length * .5f - 1, 764, 2, 7, Paper);
    }
}
