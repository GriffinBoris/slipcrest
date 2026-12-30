using Godot;
using Slipcrest.Camera;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

public partial class CopperGame
{
    // Keep existing page numbers for garage handoffs and the direct
    // keyboard shortcuts. The map is a child of Ride, outside the tabs.
    private const int Ride = 1, Games = 2, Workshop = 3, Online = 4, Chart = 5;
    private static readonly GArray LocalRows = new()
    {
        "Resume", "Map", "Swap vehicle", "Restart delivery", "Watch the tour", "Return to garage"
    };
    private static readonly GArray RoomRows = new()
    {
        "Resume", "Map", "Teleport to rider", "Challenge", "Swap vehicle", "Leave ride"
    };
    private static readonly GArray Places = new GArray { "Current position" } + CopperRun.LABEL + new GArray { "Red Basin MX" };
    public int waypoint { get; private set; }
    public bool zoomed { get; private set; }

    public GArray menu_rows() => play.screen switch
    {
        Ride => online.live ? RoomRows : LocalRows,
        Games => FieldGames.MENU,
        Workshop => FieldGames.TRIM,
        Online => online.labels(),
        Chart => Places,
        _ => []
    };

    public Vector2 map_place(int index) => index switch
    {
        0 => RideAtlas.flat(g.riders[0].As<Machine>()),
        5 => BasinMx.START,
        _ => CopperRun.STOPS[index - 1].AsVector2()
    };

    private void CheckWaypoint()
    {
        if (waypoint != 0 && map_place(0).DistanceSquaredTo(map_place(waypoint)) < 81)
            waypoint = 0;
    }

    public void panel(int page)
    {
        int old = play.screen;
        if (page != 4)
        {
            online.entering = false;
        }
        if (page == 4)
        {
            g.menu_pad = pad;
        }
        play.screen = page;
        play.row = 0;
        if (page == Chart)
        {
            g.atlas.OpenDistrict(this);
        }
        if (old == 3 && page != 3)
        {
            play.save();
            g.cameras[0].As<ChaseCamera>().initialized = false;
            g.cameras[0].As<ChaseCamera>().portrait(0.0);
            g.update_scene(0.0);
        }
        if (page == 3)
        {
            play.orbit = .76;
        }
        pause(page != 0);
        hud.Visible = true;
        hud.Set("hints", 2.8);
        menu_hold = false;
    }

    public void draw_map(Node2D ui, Vector2 size) => g.atlas.DrawDistrict(this, ui, size);

    public void navigate(int key, int button)
    {
        var k = (Key)key;
        var b = (JoyButton)button;
        int page = play.screen;
        if (page == Online && online.entering)
        {
            invite_input(key, button);
            return;
        }
        if (k == Key.Escape || b is JoyButton.B or JoyButton.Start)
        {
            if (page == Chart)
            {
                panel(Ride);
                play.row = 1;
            }
            else panel(0);
            return;
        }
        int direct = k switch { Key.M => Chart, Key.O => Online, Key.T => Workshop, Key.P => Games, _ => 0 };
        if (direct != 0)
        {
            panel(page != direct ? direct : 0);
            return;
        }
        if (k is Key.Tab or Key.E || b == JoyButton.RightShoulder)
        {
            panel(1 + page % 4);
            return;
        }
        if (k == Key.Q || b == JoyButton.LeftShoulder)
        {
            panel(page == Chart ? Online : 1 + Mathf.PosMod(page - 2, 4));
            return;
        }
        var rows = menu_rows();
        if (rows.Count == 0) return;
        if (k is Key.Down or Key.S || b == JoyButton.DpadDown)
        {
            play.row = (play.row + 1) % rows.Count;
            if (page == Chart) g.atlas.CenterDistrict(this);
            return;
        }
        if (k is Key.Up or Key.W || b == JoyButton.DpadUp)
        {
            play.row = Mathf.PosMod(play.row - 1, rows.Count);
            if (page == Chart) g.atlas.CenterDistrict(this);
            return;
        }
        bool yes = k is Key.Enter or Key.KpEnter || b == JoyButton.A;
        bool left = k is Key.Left or Key.A || b == JoyButton.DpadLeft;
        bool right = k is Key.Right or Key.D || b == JoyButton.DpadRight;
        if (page == Chart)
        {
            if (left || right)
            {
                zoomed = !zoomed;
                g.atlas.CenterDistrict(this);
            }
            else if (yes)
            {
                waypoint = play.row;
                panel(0);
            }
            else if ((k == Key.C || b == JoyButton.X) && !online.active && play.row > 0)
                Travel(play.row);
            return;
        }
        if (page == Online)
        {
            if (left || right || yes) online_choice(play.row, left ? -1 : right ? 1 : 0);
            return;
        }
        if (page == Ride)
        {
            if (yes) RideAction(rows[play.row].AsString());
            return;
        }
        if (online.active && (page == Games || online.locked()))
        {
            if (yes || left || right)
            {
                online.status = page == Workshop ? "Finish or withdraw before tuning" : "Use room challenges while online";
                panel(Online);
            }
            return;
        }
        if (page == Workshop)
        {
            if (left || right || (yes && play.row == rows.Count - 1))
            {
                play.edit(left ? -1 : 1);
                play.orbit = .76;
            }
            else if (yes) panel(0);
            return;
        }
        if (!yes) return;
        int pick = play.row;
        waypoint = 0;
        panel(0);
        play.visit(pick);
        RefreshView();
    }

    private void RideAction(string label)
    {
        switch (label)
        {
            case "Resume": panel(0); return;
            case "Map": panel(Chart); return;
            case "Swap vehicle": panel(Workshop); return;
            case "Challenge": panel(Online); return;
            case "Teleport to rider":
                panel(Online);
                play.row = 1;
                return;
            case "Leave ride":
            case "Return to garage":
                return_to_garage();
                return;
            case "Restart delivery":
            case "Watch the tour":
                panel(0);
                start(label == "Restart delivery");
                if (driving) RefreshView();
                return;
        }
    }

    private void Travel(int index)
    {
        waypoint = 0;
        panel(0);
        play.visit(index switch { 4 => 0, 5 => FieldGames.MX, _ => FieldGames.Return });
        if (index is 2 or 3) CopperRun.drop(route, g, index - 1);
        RefreshView();
    }

    private void RefreshView()
    {
        g.update_scene(0.0);
        works.render_live(g, 0.0);
    }
}
