using Godot;
using GArray = Godot.Collections.Array;
using static Slipcrest.Runtime.AtlasInk;

namespace Slipcrest.Runtime;

public partial class RideAtlas
{
    // Use the same height sampler, projected markers and clipped trail lines
    // for the delivery district. Only its stops and activity rules differ.
    private Vector2[][]? _districtRoads;
    private static readonly string[] Stops =
    [
        "Select a place to set a waypoint.",
        "Depot    /    Start and finish",
        "Pump house    /    Fit the belt",
        "Mine    /    Collect the samples",
        "Freestyle    /    Six jumps",
        "Motocross    /    Two timed laps"
    ];

    internal void OpenDistrict(CopperGame d)
    {
        var labels = d.menu_rows();
        trails = false;
        rows.Clear();
        for (int i = 0; i < labels.Count; i++)
            rows.Add(new GArray { labels[i], d.map_place(i), !d.online.active && i > 0 });
        if (_districtRoads == null)
        {
            var lap = new Vector2[BasinMx.COUNT + 1];
            for (int i = 0; i < lap.Length; i++) lap[i] = BasinMx.gate(i);
            _districtRoads = [.. d.route.legs.Select(leg => leg.GetBakedPoints()), lap];
        }
        CenterDistrict(d);
    }

    internal void CenterDistrict(CopperGame d)
    {
        index = d.play.row;
        zoom = d.zoomed ? 1 : 0;
        center = new Vector2(-65, 70);
        span = 1220;
        var at = d.map_place(index);
        if (d.zoomed || !ReliefMap.Frame.Grow(-26).HasPoint(project(at)))
        {
            center = at;
            if (d.zoomed) span = 465;
        }
        chart = _relief.Draw(d.g.sand.field, center, (float)span, _districtRoads);
    }

    internal void DrawDistrict(CopperGame d, Node2D ui, Vector2 size)
    {
        ui.Call("map_header", size, "COPPER RUN", "DISTRICT MAP", false, false);
        var pen = new AtlasInk(ui);
        DrawPlaces(pen, d.g.riders[0].As<Machine>(), true);
        pen.Label(74, 574, Stops[index], 22, Cyan, maxWidth: 464);
        pen.Label(74, 637, "DELIVERY", 27, Amber, true);
        pen.Label(74, 670, CopperRun.objective(d.route), 21, Paper, maxWidth: 464);
        if (double.IsFinite(d.route.best))
            pen.Label(74, 702, $"BEST    /    {d.route.best:F1} S", 19, Dim);
        pen.Label(74, 761, d.online.active ? "Waypoints are private in this district." :
            "Fast travel ends your timed attempt.", 19, Dim);
        DrawRelief(pen, d.g, d);
        ui.Call("map_footer", PlaceHints(index > 0 && !d.online.active));
    }

    private void DistrictRoutes(AtlasInk pen, CopperGame d)
    {
        foreach (var (id, path) in _relief.Lines)
        {
            var ink = id == 4 || (d.route.stage == id && id < 3) ? Copper : id == 3 ? Cyan : Open;
            pen.Ui.DrawPolyline(path, Keyline, 7, true);
            pen.Ui.DrawPolyline(path, ink, 3, true);
        }
        var frame = ReliefMap.Frame.Grow(-18);
        for (int i = 1; i < rows.Count; i++)
        {
            var at = project(d.map_place(i));
            if (!frame.HasPoint(at)) continue;
            float x = at.X + 179 > frame.End.X ? at.X - 175 : at.X + 25;
            float y = at.Y - 16;
            pen.Plate(x, y, 150, 32, Keyline);
            pen.Label(x + 11, y + 23, rows[i].AsGodotArray()[0].AsString().ToUpperInvariant(),
                20, index == i ? Amber : Paper, true, maxWidth: 129);
        }
        var truck = project(d.route.truck_pos);
        if (!d.route.tagging && frame.HasPoint(truck))
        {
            pen.Dot(truck, 8, Black);
            pen.Dot(truck, 5, Copper);
        }
    }
}
