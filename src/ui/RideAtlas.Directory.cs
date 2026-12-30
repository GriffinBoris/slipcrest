using Godot;
using Slipcrest.Gameplay;
using static Slipcrest.Runtime.AtlasInk;
using static System.Math;
using static System.FormattableString;

namespace Slipcrest.Runtime;

public partial class RideAtlas
{
    private const float Mile = 1609.344f, Foot = .3048f;

    public void draw(Node2D ui, Vector2 size)
    {
        var g = ui.Get("game").As<RideGame>();
        var pen = new AtlasInk(ui);
        ui.Call("map_header", size, location(g, 0).ToUpperInvariant(), trails ? "ISLAND TRACKS" : CourseView ? "COURSE MAP" : "ISLAND MAP", _available != 0, trails);
        var m = g.riders[0].As<Machine>();
        if (trails) DrawTrailList(pen, g, m);
        else DrawPlaces(pen, m, CourseView);
        DrawRelief(pen, g);
        bool travel = TravelAvailable(g);
        string hints = CourseView ? "{vertical}  Place       {sides}  Zoom       {ok}  " + (zoom == 1 ? "Overview" : "Inspect") : trails
            ? "{vertical}  Track       {sides}  Zoom       {reset}  Reverse       {ok}  Pin start" + (travel ? "       {cam}  Fast travel" : "")
            : PlaceHints(travel);
        ui.Call("map_footer", hints);
    }

    private string PlaceHints(bool travel) =>
        "{vertical}  Place       {sides}  Zoom       {ok}  " + (index == 0 ? "Clear pin" : "Pin") +
        (travel ? "       {cam}  Fast travel" : "");

    private void DrawPlaces(AtlasInk pen, Machine m, bool focused = false)
    {
        int visible = focused ? 9 : 14;
        int pitch = focused ? 46 : 30;
        int start = Clamp(index - visible + 1, 0, Max(0, _rows.Count - visible));
        const int top = 232;
        var origin = _rows[0].At;
        if (_rows.Count > visible)
        {
            pen.Plate(546, top, 4, 410, Edge);
            pen.Plate(546, top + 410f * start / _rows.Count, 4, 410f * visible / _rows.Count, Cyan);
            pen.Label(538, 666, $"{index + 1} / {_rows.Count}", 19, Dim, align: 2);
        }
        for (int j = start; j < Min(start + visible, _rows.Count); j++)
        {
            int y = top + (j - start) * pitch;
            var entry = _rows[j];
            bool selected = j == index;
            pen.Plate(74, y, 464, pitch - 3, selected ? Copper : Slate);
            if (!focused && entry.Travel && !selected) pen.Plate(74, y, 4, pitch - 3, Cyan);
            pen.Label(91, y + (focused ? 30 : 21), entry.Name.ToUpperInvariant(), focused ? 25 : 21, selected ? Black : Paper, true, maxWidth: 332);
            float meters = entry.At.DistanceTo(origin);
            string distance = j == 0 ? "YOU" : meters < Mile * .25f ? Invariant($"{meters / Foot:F0} FT") : Invariant($"{meters / Mile:F1} MI");
            pen.Label(523, y + (focused ? 28 : 20), distance, focused ? 18 : 16, selected ? Black : Dim, align: 2);
        }
        if (focused) return;
        string dailyLabel = day == daily ? "COMPLETE" : Invariant($"{daily_air:F1} S AIR     +75 CR");
        pen.Label(74, 687, $"DAILY    /    {dailyLabel}", 27, Amber, true);
        string vehicle = RideGame.RIDES[m.kind].AsString().ToUpperInvariant();
        pen.Label(74, 724, Invariant($"{vehicle}    /    {xp[m.kind] / Mile:F1} MI      •      {calls} RECOVERIES"), 19, Cyan, maxWidth: 460);
        pen.Label(74, 758, "Drive 5 mi per vehicle to unlock Midnight.", 19, Dim);
        if (@record > 0) pen.Label(74, 790, Invariant($"BEST RECOVERY    /    {@record:F1} S"), 19, Dim);
    }

    private void DrawTrailList(AtlasInk pen, RideGame g, Machine m)
    {
        Span<int> ids = stackalloc int[TrailBook.Count];
        int count = 0;
        for (int i = 0; i < TrailBook.Count; i++)
            if (Listed(i)) ids[count++] = i;
        int start = Clamp(ids[..count].IndexOf(road) - 3, 0, Max(0, count - 7));
        bool crew = g.active > 1 || g.session is RoomRide;
        for (int j = start; j < Min(start + 7, count); j++)
        {
            int i = ids[j], y = 231 + (j - start) * 44;
            bool selected = i == road;
            bool collected = (_book.Personal & (1 << i)) != 0;
            var route = Trail.All[i];
            pen.Plate(74, y, 464, 40, selected ? Copper : Slate);
            pen.Label(91, y + 28, $"{i + 1:00}", 21, selected ? Black : collected ? Cyan : Dim, true);
            pen.Label(141, y + 28, route.Name.ToUpperInvariant(), 25, selected ? Black : Paper, true);
            pen.Label(522, y + 27, Invariant($"{route.Length / Mile:F2} MI"), 18, selected ? Black : Dim, align: 2);
            if (collected) pen.Plate(74, y, 5, 40, Cyan);
            if (crew && (_book.Crew & (1 << i)) != 0) pen.Dot(new(413, y + 20), 4, selected ? Black : Amber);
        }
        pen.Plate(74, 553, 464, 153, Slate);
        pen.Label(91, 583, returning ? "RETURN" : "OUTBOUND", 23, Amber, true);
        int ms = _book.Best(road, returning, m.kind);
        string best = ms > 0 ? Duration(ms * .001) : "—";
        pen.Label(521, 581, RideGame.RIDES[m.kind].AsString().ToUpperInvariant() + "   /   BEST   " + best, 17, Paper, align: 2, maxWidth: 292);
        pen.Label(91, 610, Invariant($"+{_relief.Climb / Foot:F0} FT      −{_relief.Descent / Foot:F0} FT       {100 * _relief.Grade:F0}% MAX GRADE"), 17, Dim);
        for (int i = 0; i < 3; i++) pen.Plate(92, 627 + i * 31, 428, 1, Edge);
        pen.Ui.DrawPolyline(_relief.Section, Amber, 2.6f, true);
        pen.Dot(_relief.Section[0], 5, Cyan);
        pen.Dot(_relief.Section[^1], 5, Copper);
        pen.Label(74, 746, $"TRACKS    {trail_count} / {TrailBook.Count}", 25, Cyan, true);
        if (crew) pen.Label(537, 746, $"CREW    {crew_count} / {count}", 25, Amber, true, 2);
        float step = 467f / TrailBook.Count;
        for (int i = 0; i < TrailBook.Count; i++)
            pen.Plate(74 + step * i, 758, step - 4, 5, (_book.Personal & (1 << i)) == 0 ? Edge : Cyan);
        pen.Label(74, 796, every_track ? "Sundial livery unlocked." : "Ride every track to unlock the Sundial livery.", 19, Dim);
    }
}
