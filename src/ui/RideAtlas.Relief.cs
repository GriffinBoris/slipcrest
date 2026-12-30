using Godot;
using Slipcrest.Gameplay;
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
        const int size = 19;
        _taken.Clear();
        _taken.Add(new(607, 97, 44, 70));
        _taken.Add(new(607, 731, 260, 52));
        if (span > 4000) _taken.Add(new(940, 80, 220, 60));
        for (int i = 0; i < rows.Count; i++)
        {
            var at = project(rows[i].AsGodotArray()[1].AsVector2());
            float r = i == 0 ? 17 : 9;
            if (frame.HasPoint(at)) _taken.Add(new(at.X - r, at.Y - r, 2 * r, 2 * r));
        }
        bool region = span > 20000;
        if (region) EasternParks(pen, frame);
        for (int pass = 0; pass < 2; pass++)
        {
            for (int i = 1; i < rows.Count; i++)
            {
                // The chosen place comes first. Salvage stays unnamed.
                var row = rows[i].AsGodotArray();
                if ((i == index) != (pass == 0) || i != index && !row[2].AsBool()) continue;
                var place = row[1].AsVector2();
                if (region && i != index && place.X > 11000) continue;
                var at = project(place);
                if (!frame.Grow(-12).HasPoint(at)) continue;
                string name = row[0].AsString().ToUpperInvariant();
                float w = pen.Width(name, size) + 8, gap = i == index ? 26 : 12;
                ReadOnlySpan<Vector2> spots = [new(at.X + gap, at.Y - 10), new(at.X - gap - w, at.Y - 10),
                    new(at.X - w * .5f, at.Y - gap - 20), new(at.X - w * .5f, at.Y + gap)];
                foreach (var spot in spots)
                {
                    var box = new Rect2(spot, w, 20);
                    if (!frame.Grow(-8).Encloses(box) || _taken.Exists(taken => taken.Intersects(box))) continue;
                    _taken.Add(box);
                    pen.Label(spot.X + 4, spot.Y + 17, name, size, i == index ? Amber : Paper, true, outline: 5);
                    break;
                }
            }
        }
        // The parks lie seven miles east of the canyon. Point to them.
        if (region || span < 4000) return;
        var parks = project(new(12288, 0));
        if (parks.X < frame.End.X - 20) return;
        string sign = Invariant($"EASTERN PARKS    {(12288 - center.X) / Mile:F0} MI");
        float y = Mathf.Clamp(parks.Y, frame.Position.Y + 90, frame.End.Y - 60), end = frame.End.X - 34;
        var plate = new Rect2(end - pen.Width(sign, size) - 14, y - 17, pen.Width(sign, size) + 40, 32);
        pen.Plate(plate.Position.X, plate.Position.Y, plate.Size.X, plate.Size.Y, Keyline);
        pen.Label(plate.Position.X + 10, y + 6, sign, size, Paper, true);
        pen.Ui.DrawColoredPolygon([new(end + 6, y - 7), new(end + 18, y - 1), new(end + 6, y + 5)], Copper);
    }

    private void EasternParks(AtlasInk pen, Rect2 frame)
    {
        var at = project(new(12288, -800));
        if (!frame.Grow(-60).HasPoint(at)) return;
        float w = pen.Width("EASTERN PARKS", 21) + 8;
        var box = new Rect2(at.X - w * .5f, at.Y - 26, w, 24);
        _taken.Add(box);
        pen.Label(at.X, at.Y - 6, "EASTERN PARKS", 21, Paper, true, 1, 5);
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

    private void DrawRelief(AtlasInk pen, RideGame g, CopperGame? district = null)
    {
        var frame = ReliefMap.Frame;
        var ui = pen.Ui;
        var player = g.riders[0].As<Machine>();
        string title = trails ? $"{road + 1:00}    /    {Selection.Name.ToUpperInvariant()}" :
            rows[index].AsGodotArray()[0].AsString().ToUpperInvariant();
        pen.Label(590, 61, title, 30, Paper, true, maxWidth: 545);
        string scale = trails ? zoom switch { 0 => "CANYON", 1 => "ROUTE", _ => "TRAILHEAD" }
            : zoom switch { 0 => "AREA", 1 => "DETAIL", _ => "REGION" };
        pen.Label(1510, 59, Invariant($"{scale}     /     {span / Mile:F2} MI ACROSS"), 19, Dim, align: 2);
        if (chart == null) return;
        ui.DrawTextureRect(chart, frame, false);
        var grid = new Color(0xd8d1a724);
        for (int i = 1; i < 8; i++)
        {
            pen.Plate(590 + i * 115, 80, 1, 720, grid);
            pen.Plate(590, 80 + i * 90, 920, 1, grid);
        }

        if (district != null) DistrictRoutes(pen, district);
        else if (CourseView) DrawCourse(pen, g);
        else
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
            for (int i = 1; i < rows.Count; i++)
            {
                var row = rows[i].AsGodotArray();
                var pos = project(row[1].AsVector2());
                if (!frame.Grow(-12).HasPoint(pos)) continue;
                pen.Dot(pos, 8, Black);
                pen.Dot(pos, 5, row[2].AsBool() ? Paper : Amber);
            }
            var cursor = project(rows[index].AsGodotArray()[1].AsVector2());
            if (frame.Grow(-24).HasPoint(cursor))
            {
                ui.DrawArc(cursor, 22, 0, Mathf.Tau, 48, Black, 6, true);
                ui.DrawArc(cursor, 22, 0, Mathf.Tau, 48, Amber, 3, true);
            }
            if (district == null && !CourseView) PlaceNames(pen, frame);
        }

        if (!trails && span > 4000)
        {
            // The shoreline runs the width of the survey, so its name stays
            // in the middle of the sheet.
            var coast = project(new Vector2(center.X, -3072));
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
        if (district != null ? district.waypoint > 0 : has_pin)
        {
            var waypoint = project(district != null ? district.map_place(district.waypoint) : pin);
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
