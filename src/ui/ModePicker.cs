#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class ModePicker : RefCounted
{
    // The first tile is always a one-press free ride. Setup and Workshop
    // stay in the same place regardless of which modes the device supports.
    public static readonly GArray ACTIONS = new GArray { "Ride setup", "Workshop", "Back" };
    public static readonly GArray SOLO = new GArray
    {
        "Ride",
        "Valley sprint",
        "Freestyle",
        "Hill climb",
        "Delivery route",
        "Half-mile drag",
        "Red Basin MX",
        "Parks & games",
        "Build a course",
        "Custom race"
    } + ACTIONS;
    public static readonly GArray SPLIT = new GArray
    {
        "Ride",
        "Valley sprint",
        "Freestyle",
        "Hill climb",
        "Follow the leader",
        "Half-mile drag",
        "Build a course",
        "Custom race",
        "Tow rescue"
    } + ACTIONS;
    public static readonly GDict SUBTITLE = new GDict
    {
        ["Ride"] = "Open dunes",
        ["Valley sprint"] = "5 gates",
        ["Freestyle"] = "60 seconds",
        ["Hill climb"] = "30 seconds",
        ["Delivery route"] = "Haul cargo",
        ["Half-mile drag"] = "Standing start",
        ["Red Basin MX"] = "2 laps",
        ["Parks & games"] = "Tricks and tag",
        ["Build a course"] = "Place gates",
        ["Custom race"] = "Saved route",
        ["Follow the leader"] = "Chase the trail"
    };

    public static string move(GArray items, string action, string cmd)
    {
        int count = items.Count - ACTIONS.Count;
        int index = items.IndexOf(action);
        bool footer = index >= count;
        int row = footer ? 5 : index / 2;
        int column = footer ? index - count : index % 2;
        if (cmd == "up" || cmd == "down")
        {
            row = Mathf.PosMod(row + (cmd == "down" ? 1 : -1), 6);
            if (footer)
            {
                column = column == 2 ? 1 : 0;
            }
        }
        else
        {
            column = Mathf.PosMod(column + (cmd == "right" ? 1 : -1), footer ? 3 : 2);
        }
        return (row == 5 ? items[count + column] : items[Math.Min(row * 2 + column, count - 1)]).AsString();
    }

    public static bool locked(RideGame g, string id)
    {
        return id == "Custom race" && !g.@event.worlds.ContainsKey(g.world_seed);
    }

    public static int activity(RideGame g, string id)
    {
        return id == "Ride" ? RideEvents.FREE : RideEvents.NAMES.IndexOf(id);
    }

    public static string explain(RideGame g, int kind)
    {
        if (kind == RideEvents.FREE && g.layout == 0)
        {
            return "Explore at your own pace. Set your vehicle and starting point in Ride setup.";
        }
        if (kind == RideEvents.BUILD)
        {
            return "Drive your line and place at least two gates. Pause to save and race your course.";
        }
        return RideEvents.HELP[kind].AsString();
    }

    public static void icon(Node2D ui, Vector2 p, string id, Color col)
    {
        if (id == "Ride" || id == "Hill climb")
        {
            int height = id == "Hill climb" ? 17 : 9;
            ui.Call("stroke", new Vector2[]
            {
                p + new Vector2(-20, 10),
                p + new Vector2(-9, -5),
                p + new Vector2(-2, 2),
                p + new Vector2(8, -height),
                p + new Vector2(20, 10)
            }, col, 3.0);
            ui.DrawLine(p + new Vector2(-18, 13), p + new Vector2(19, 13), col, 2.0f, true);
            if (id == "Ride")
            {
                ui.Call("disc", p + new Vector2(-10, -14), 4.0, col);
            }
        }
        else if (id == "Valley sprint" || id == "Custom race" || id == "Red Basin MX")
        {
            ui.DrawLine(p + new Vector2(-12, 17), p + new Vector2(-12, -16), col, 3.0f, true);
            for (int j = 0; j < 3; j++)
            {
                for (int k = 0; k < 4; k++)
                {
                    if ((j + k) % 2 == 0 || id == "Valley sprint")
                    {
                        ui.Call("box", p.X - 12 + k * 7, p.Y - 15 + j * 6, 7, 6, col);
                    }
                }
            }
            if (id == "Red Basin MX")
            {
                ui.DrawLine(p + new Vector2(-5, 14), p + new Vector2(16, 14), col, 3.0f, true);
            }
        }
        else if (id == "Delivery route")
        {
            Vector2 a = p + new Vector2(0, -17);
            Vector2 b = p + new Vector2(16, -9);
            Vector2 c = p + new Vector2(-16, -9);
            ui.Call("stroke", new Vector2[] { a, b, b + new Vector2(0, 18), p + new Vector2(0, 17), c + new Vector2(0, 18), c, a }, col, 2.8);
            ui.Call("stroke", new Vector2[] { b, p, c }, col, 2.8);
            ui.DrawLine(p, p + new Vector2(0, 17), col, 2.8f, true);
        }
        else if (id == "Build a course" || id == "Tow rescue")
        {
            Vector2 a = p + new Vector2(-14, 12);
            Vector2 b = p + new Vector2(14, -12);
            ui.Call("stroke", new Vector2[] { a, a + new Vector2(0, -12), b + new Vector2(0, 12), b }, col, 3.0);
            ui.Call("disc", a, 5.0, col);
            ui.Call("disc", b, 5.0, col);
        }
        else if (id == "Freestyle" || id == "Parks & games")
        {
            Vector2[] points = Array.Empty<Vector2>();
            for (int k = 0; k < 11; k++)
            {
                Append(ref points, p + Vector2.FromAngle((float)(k * Math.Tau / 10.0 - Math.PI * .5)) * (float)(k % 2 == 0 ? 18.0 : 8.0));
            }
            ui.Call("stroke", points, col, 3.0);
        }
        else
        {
            for (int k = 0; k < (id == "Half-mile drag" ? 3 : 2); k++)
            {
                Vector2 tip = p + new Vector2(12 * k - 5, 0);
                ui.Call("stroke", new Vector2[] { tip + new Vector2(-10, -13), tip, tip + new Vector2(-10, 13) }, col, 3.5);
            }
        }
    }

    public static void draw(Node2D ui, Vector2 s, GArray items, string selected, string hint)
    {
        RideGame g = ui.Get("game").As<RideGame>();
        double y = 202.0 + (s.Y - 900.0) * .35;
        int cols = items.Count - ACTIONS.Count;
        Color muted = new Color("c4d1d7");
        for (int i = 0; i < cols; i++)
        {
            string id = items[i].AsString();
            bool active = id == selected;
            bool unavailable = locked(g, id);
            double x = 79.0 + 344.0 * (i % 2);
            double top = y + 94.0 * (i / 2);
            bool wide = id == "Tow rescue";
            double w = wide ? 678.0 : 334.0;
            string title = id == "Ride" ? "Free ride" : id;
            string description = unavailable ? "Save a course first" : SUBTITLE.GetValueOrDefault(id, "").AsString();
            ui.Call("slash", x, top, w, 85, active ? ui.Get("ORANGE").AsColor() : new Color("0e1c29e8"));
            if (wide)
            {
                description = "Pull your partner free";
                ui.Call("txt", new Vector2((float)(x + w - 31), (float)(top + 51)), "‹   " + g.value(id) + "   ›", 23, active ? ui.Get("PAPER").AsColor() : ui.Get("CYAN").AsColor(), ui.Get("body").As<Font>(), 2);
            }
            icon(ui, new Vector2((float)(x + 43), (float)(top + 42)), id, active ? ui.Get("PAPER").AsColor() : (unavailable ? ui.Get("DIM").AsColor() : ui.Get("CYAN").AsColor()));
            ui.Call("txt", new Vector2((float)(x + 81), (float)(top + 39)), title.ToUpperInvariant(), 31, unavailable && !active ? ui.Get("DIM").AsColor() : ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
            ui.Call("txt", new Vector2((float)(x + 82), (float)(top + 66)), description, 19, active ? ui.Get("PAPER").AsColor() : muted);
        }
        y += 480.0;
        for (int i = 0; i < ACTIONS.Count; i++)
        {
            double x = 79.0 + i * 230.0;
            bool active = ACTIONS[i].AsString() == selected;
            ui.Call("slash", x, y, 218, 54, active ? ui.Get("ORANGE").AsColor() : new Color("162536da"), 8.0);
            ui.Call("txt", new Vector2((float)(x + 109), (float)(y + 36)), ACTIONS[i].AsString().ToUpperInvariant(), 26, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>(), 1);
        }
        int kind = activity(g, selected);
        if (kind >= 0)
        {
            hint = explain(g, kind);
            if (locked(g, selected))
            {
                hint = "Choose Build a course and save a route on this landscape to unlock the race.";
            }
        }
        ui.Call("txt", new Vector2(87, s.Y - 105), hint, 21, ui.Get("PAPER").AsColor(), ui.Get("body").As<Font>(), 0, 3);
        string help = kind < 0 || locked(g, selected) ? "A / Enter    Select" : "A / Enter    Ride";
        if (selected == "Tow rescue")
        {
            help += "         ←  →    Distance";
        }
        else if (kind >= 0 && !locked(g, selected))
        {
            help += "         RB / E    Ride setup";
        }
        ui.Call("txt", new Vector2(87, s.Y - 52), help + "         B / Esc    Back", 20, muted, ui.Get("body").As<Font>(), 0, 3);
    }
}
