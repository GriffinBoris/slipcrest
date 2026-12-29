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
        pen.Plate(0, 0, size.X, size.Y, new Color(0x080f19fc));
        ui.Call("mark", 75, 53, .92);
        pen.Label(153, 75, $"FIELD GUIDE     /     {g.world_seed:000000}", 20, Cyan);
        pen.Label(70, 149, trails ? "SUNDIAL CANYON" : "DESERT MAP", trails ? 65 : 74, Paper, true);
        if (_available != 0)
        {
            pen.Label(75, 195, "PLACES", 27, trails ? Dim : Paper, true);
            pen.Label(192, 195, "TRAILS", 27, trails ? Paper : Dim, true);
            pen.Label(538, 193, "Q / E     •     LB / RB", 18, Dim, align: 2);
            pen.Plate(75, 206, 463, 2, Edge);
            pen.Plate(trails ? 193 : 75, 204, 79, 5, Copper);
        }
        var m = g.riders[0].As<Machine>();
        if (trails) DrawTrailList(pen, g, m);
        else DrawPlaces(pen, m);
        DrawRelief(pen, g);
        pen.Plate(74, 821, 1436, 2, Edge);
        string fast = TravelAvailable(g)
            ? "       X / C   Fast travel" : "";
        string hints = trails
            ? "↑ ↓   Trail       ← →   Zoom       Y / R   Reverse       A / Enter   Pin start"
            : "↑ ↓   Place       ← →   Zoom       A / Enter   " + (index == 0 ? "Clear pin" : "Pin");
        pen.Label(74, 864, hints + fast, 22, Paper, maxWidth: 1230);
        pen.Label(1510, 864, "B / Esc   Back", 22, Dim, align: 2);
    }

    private void DrawPlaces(AtlasInk pen, Machine m)
    {
        int start = Clamp(index - 4, 0, Max(0, rows.Count - 9));
        int top = _available == 0 ? 183 : 232;
        var origin = rows[0].AsGodotArray()[1].AsVector2();
        if (rows.Count > 9)
        {
            pen.Plate(546, top, 4, 410, Edge);
            pen.Plate(546, top + 410f * start / rows.Count, 4, 410f * 9 / rows.Count, Cyan);
            pen.Label(538, 666, $"{index + 1} / {rows.Count}", 19, Dim, align: 2);
        }
        for (int j = start; j < Min(start + 9, rows.Count); j++)
        {
            int y = top + (j - start) * 46;
            var entry = rows[j].AsGodotArray();
            bool selected = j == index;
            pen.Plate(74, y, 464, 42, selected ? Copper : Slate);
            if (j >= 1 && j <= CoastDrops.Count && !selected) pen.Plate(74, y, 4, 42, Cyan);
            pen.Label(91, y + 30, entry[0].AsString().ToUpperInvariant(), 25, selected ? Black : Paper, true, maxWidth: 332);
            float miles = entry[1].AsVector2().DistanceTo(origin) / Mile;
            pen.Label(523, y + 28, Invariant($"{miles:F1} MI"), 18, selected ? Black : Dim, align: 2);
        }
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
            var route = SundialTrail.All[i];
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
        pen.Label(74, 746, $"TRAILS    {trail_count} / 13", 25, Cyan, true);
        if (crew) pen.Label(537, 746, $"CREW    {crew_count} / {count}", 25, Amber, true, 2);
        for (int i = 0; i < TrailBook.Count; i++)
            pen.Plate(74 + 36 * i, 758, 31, 5, (_book.Personal & (1 << i)) == 0 ? Edge : Cyan);
        pen.Label(74, 796, has_sundial ? "Sundial livery unlocked." : "Ride all 13 trails to unlock the Sundial livery.", 19, Dim);
    }
}
