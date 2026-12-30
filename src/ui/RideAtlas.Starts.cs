using Godot;
using static Slipcrest.Runtime.AtlasInk;

namespace Slipcrest.Runtime;

// Choose where a ride begins on the same survey map riders open from the
// pause menu. The garage camera shows the highlighted place beside it.
public partial class RideAtlas
{
    private readonly List<int> _starts = [];
    private int _entered;
    private ulong _chartStart;
    public bool choosing { get; private set; }
    internal int Start => _starts[index];

    internal void ChooseStart(RideGame g, int site, bool marked, bool wash)
    {
        OpenChart(g);
        zoom = 0;
        _courseLines = null;
        _rows.Clear();
        _starts.Clear();
        // The rider in the garage takes the row the map keeps for "you".
        _rows.Add(new("Garage", flat(g.riders[0].As<Machine>()), false));
        _starts.Add(site);
        foreach (ref readonly var place in Places.All)
        {
            if (place.Id == Places.Heron && !wash) continue;
            _rows.Add(new(place.Name, place.At, true));
            _starts.Add(place.Id);
        }
        if (marked)
        {
            _rows.Add(new(g.place_name(RideGame.MARKED), g.start_at(RideGame.MARKED), true));
            _starts.Add(RideGame.MARKED);
        }
        index = _entered = Math.Max(1, _starts.IndexOf(site, 1));
        choosing = true;
        _chartStart = 0;
        if (g.views.Count != 0) redraw(g);
    }

    /// <summary>Move to the nearest place that way, or finish. Return true
    /// when the rider confirms rather than backing out.</summary>
    internal bool PressStart(string cmd)
    {
        if (cmd is "ok" or "back" or "pause")
        {
            if (cmd != "ok") index = _entered;
            choosing = false;
            return cmd == "ok";
        }
        if (cmd is "next_tab" or "prev_tab")
            index = 1 + Mathf.PosMod(index - 1 + (cmd == "next_tab" ? 1 : -1), _rows.Count - 1);
        else
            index = Toward(cmd switch
            {
                "up" => Vector2.Up,
                "down" => Vector2.Down,
                "left" => Vector2.Left,
                "right" => Vector2.Right,
                _ => Vector2.Zero
            });
        return false;
    }

    private int Toward(Vector2 way)
    {
        int best = index;
        float least = float.MaxValue;
        for (int i = 1; i < _rows.Count; i++)
        {
            var offset = _rows[i].At - _rows[index].At;
            float along = offset.Dot(way), aside = Math.Abs(offset.Cross(way));
            float cost = along + 1.7f * aside;
            if (along <= 0 || aside > 2.5f * along || cost >= least) continue;
            least = cost;
            best = i;
        }
        return best;
    }

    internal void DrawStarts(Node2D ui, Vector2 size, string context)
    {
        var g = ui.Get("game").As<RideGame>();
        var pen = new AtlasInk(ui);
        var corner = new Vector2(79, 232);
        float scale = Math.Min((size.Y - 372) / ReliefMap.Frame.Size.Y, .56f * size.X / ReliefMap.Frame.Size.X);
        ui.Call("mark", 86, 56, 1.0);
        pen.Label(173, 79, context, 22, Paper);
        pen.Label(77, 172, "CHOOSE A START", 86, Paper, true);
        pen.Plate(corner.X, corner.Y, ReliefMap.Frame.Size.X * scale, ReliefMap.Frame.Size.Y * scale, Slate);
        ui.Call("inset", ReliefMap.Frame.Position, corner, scale);
        DrawRelief(pen, g);
        ui.Call("inset", Vector2.Zero, Vector2.Zero, 1f);
        string guide = Start == RideGame.MARKED ? "Ride your own line again with its tracks in place." : Places.Get(Start).Guide;
        pen.Label(87, size.Y - 101, guide, 22, Paper, outline: 3);
        ui.Call("legend", new Vector2(87, size.Y - 50), "{arrows}  Move       {tabs}  Next       {ok}  Start here       {back}  Back", 21, Dim, 0, 3);
        pen.Label(size.X - 80, size.Y - 91, _rows[index].Name.ToUpperInvariant(), 56, Paper, true, 2, 4);
        pen.Label(size.X - 80, size.Y - 54, g.value("Weather").ToUpperInvariant(), 22, Cyan, align: 2, outline: 3);
    }
}
