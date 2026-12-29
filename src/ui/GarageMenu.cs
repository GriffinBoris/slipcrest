#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class GarageMenu : RefCounted
{
    public static readonly GArray SPLIT_SETUP = new GArray { "Ride", "Activity", "Screen", "Rider 1", "Rider 2", "Drop zone", "Weather", "Dune seed", "Sandworms", "Back" };
    public static readonly GDict PAGES = new GDict
    {
        ["Single Player"] = ModePicker.SOLO,
        ["Multiplayer"] = new GArray { "Ride with friend", "Online events", "Split screen", "Back" },
        ["Split screen"] = ModePicker.SPLIT,
        ["Ride setup"] = new GArray { "Ride", "Activity", "Rider 1", "Drop zone", "Weather", "Dune seed", "Sandworms", "Back" },
        ["Settings"] = new GArray { "Controls", "Preferences", "Graphics", "Vibration", "Shake", "Air steering", "Audio", "Back" }
    };
    public static readonly GDict HINTS = new GDict
    {
        ["Single Player"] = "Explore the dunes, race or take on a delivery.",
        ["Multiplayer"] = "Host a ride, join friends or share this screen.",
        ["Ride with friend"] = "Create a room, enter a code or browse public rides.",
        ["Online events"] = "Host or join a private race or game of tag.",
        ["Split screen"] = "Two riders on this device. Choose a layout and vehicles.",
        ["Tow rescue"] = "Choose a distance, then pull your partner out of the sand.",
        ["Delivery route"] = "Drive between the depot, pump house and mine.",
        ["Red Basin MX"] = "Race the motocross circuit against the clock.",
        ["Parks & games"] = "Pick a jump line, practice tricks or play tag.",
        ["Ride setup"] = "Choose an activity, starting point and conditions.",
        ["Workshop"] = "Change parts, paint and performance.",
        ["Preferences"] = "Adjust handling, frame target, HUD and sound.",
        ["Updates"] = "Check for a new version of Slipcrest.",
        ["Settings"] = "Controls, display, handling and sound.",
        ["Dune seed"] = "Choose a landscape or select to generate a new one.",
        ["Sandworms"] = "Toggle sandworms in free ride.",
        ["Graphics"] = "Select High or Performance. Set resolution in Preferences."
    };
    public static readonly GDict TITLES = new GDict
    {
        ["Rider 1"] = "Player 1",
        ["Rider 2"] = "Player 2",
        ["Screen"] = "Layout",
        ["Ride with friend"] = "Online free ride",
        ["Online events"] = "Online races & tag",
        ["Shake"] = "Camera shake"
    };
    public string page = "";
    public GArray parents = new GArray();
    public string setup_from = "Ride setup";
    public GArray actions = new GArray();
    public int catalog_state = -1;

    public bool picking()
    {
        return page is "Single Player" or "Split screen";
    }

    public GArray catalog(RideGame g)
    {
        int state = (g.layout != 0 ? 1 : 0) + 2 * (g.updates.enabled() ? 1 : 0);
        if (state != catalog_state)
        {
            catalog_state = state;
            actions = new GArray
            {
                "Single Player",
                "Multiplayer",
                "Split screen",
                "Settings",
                "Ride setup",
                "Delivery route",
                "Red Basin MX",
                "Parks & games",
                "Online events",
                "Ride",
                "Screen",
                "Ride with friend",
                "Tow rescue",
                "Rider 1",
                "Back",
                "Graphics",
                "Vibration",
                "Shake",
                "Air steering",
                "Audio"
            };
            if (g.layout != 0)
            {
                actions.Add("Rider 2");
            }
            actions += new GArray { "Workshop", "Activity", "Drop zone", "Weather", "Dune seed", "Sandworms", "Controls", "Preferences" } + RideEvents.NAMES.GetSliceRange(1, RideEvents.NAMES.Count);
            if (g.updates.enabled())
            {
                actions.Add("Updates");
            }
            actions.Add("Quit");
        }
        return actions;
    }

    public void reset()
    {
        page = "";
        parents.Clear();
    }

    public GArray items(RideGame g)
    {
        if (page == "Ride setup" && g.layout != 0)
        {
            return SPLIT_SETUP;
        }
        if (page != "")
        {
            return PAGES[page].AsGodotArray();
        }
        GArray main = new GArray { "Single Player", "Multiplayer", "Workshop", "Settings" };
        if (g.updates.enabled())
        {
            main.Add("Updates");
        }
        return main + new GArray { "Quit" };
    }

    public void enter(RideGame g, string next)
    {
        if (next == "Ride setup")
        {
            setup_from = g.rows()[g.cursor].AsString();
        }
        parents.Add(page);
        page = next;
        if (picking())
        {
            g.layout = page == "Single Player" ? 0 : Math.Max(1, g.layout);
            g.activity = RideEvents.FREE;
            if (g.site == RideGame.MARKED && !g.marked_available())
            {
                g.site = 0;
            }
        }
        g.cursor = g.rows().IndexOf(items(g)[0]);
        if (picking())
        {
            if (g.riders.Count != (g.layout != 0 ? 2 : 1))
            {
                g.showcase();
            }
        }
    }

    public bool press(RideGame g, string cmd)
    {
        GArray ids = g.rows();
        string action = ids[g.cursor].AsString();
        GArray visible = items(g);
        if (picking() && visible.Contains(action))
        {
            if (cmd is "up" or "down" or "left" or "right")
            {
                if (action == "Tow rescue" && (cmd is "left" or "right"))
                {
                    return false;
                }
                string target = ModePicker.move(visible, action, cmd);
                g.cursor = ids.IndexOf(target);
                if (new GArray { action, target }.Contains("Tow rescue"))
                {
                    g.showcase();
                }
                int focus = ModePicker.activity(g, target);
                if (focus >= 0 && !ModePicker.locked(g, target))
                {
                    g.activity = focus;
                }
                return true;
            }
            if ((cmd is "ok" or "next_tab") && ModePicker.activity(g, action) >= 0)
            {
                if (ModePicker.locked(g, action))
                {
                    g.notify_user("Save a course on this landscape first");
                    return true;
                }
                g.activity = ModePicker.activity(g, action);
                if (cmd == "next_tab")
                {
                    enter(g, "Ride setup");
                    return true;
                }
            }
        }
        if (cmd is "up" or "down")
        {
            int step = cmd == "down" ? 1 : -1;
            int index = Mathf.PosMod(visible.IndexOf(action) + step, visible.Count);
            g.cursor = ids.IndexOf(visible[index]);
            if (new GArray { action, visible[index] }.Contains("Tow rescue"))
            {
                g.showcase();
            }
            return true;
        }
        if ((cmd is "back" or "pause" or "prev_tab") || (cmd == "ok" && action == "Back"))
        {
            g.cursor = page != "" ? ids.IndexOf(page == "Ride setup" ? setup_from : page) : 0;
            page = parents.Count != 0 ? PopAt(parents, parents.Count - 1).AsString() : "";
            if (action == "Tow rescue")
            {
                g.showcase();
            }
            return true;
        }
        if (cmd == "next_tab")
        {
            if (page == "")
            {
                enter(g, "Settings");
            }
            return true;
        }
        if (cmd == "ok" && PAGES.ContainsKey(action))
        {
            enter(g, action);
            return true;
        }
        return false;
    }

    public void draw(Node2D ui, Vector2 s)
    {
        RideGame g = ui.Get("game").As<RideGame>();
        bool main = page == "";
        string selected = g.rows()[g.cursor].AsString();
        GArray visible = items(g);
        string header = main ? "SLIPCREST" : page.ToUpperInvariant();
        string context = main ? "GARAGE" : "SLIPCREST";
        if (parents.Count != 0 && parents[parents.Count - 1].AsString() != "")
        {
            context += "     /     " + parents[parents.Count - 1].AsString().ToUpperInvariant();
        }
        ui.Call("mark", 86, 56, 1.0);
        ui.Call("txt", new Vector2(173, 79), context, 22, ui.Get("PAPER").AsColor());
        ui.Call("txt", new Vector2(77, picking() ? 172 : 184), header, main ? 111 : 86, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
        if (picking())
        {
            ModePicker.draw(ui, s, visible, selected, HINTS.GetValueOrDefault(selected, "").AsString());
            if (ModePicker.activity(g, selected) >= 0 || (selected is "Tow rescue" or "Ride setup" or "Workshop"))
            {
                vehicle_info(ui, s, selected);
            }
            return;
        }
        bool setup = page == "Ride setup";
        double y = (setup ? 209.0 : 243.0) + .26 * (s.Y - 900.0);
        for (int i = 0; i < visible.Count; i++)
        {
            string id = visible[i].AsString();
            bool chosen = selected == id;
            bool large = main && i < 2;
            bool online = page == "Multiplayer" && id != "Back";
            double height = online ? 106.0 : (large ? 90.0 : (setup && g.layout != 0 ? 50.0 : 59.0));
            if (main && i == 2)
            {
                y += 33.0;
            }
            if (chosen)
            {
                ui.Call("slash", 73, y, 552, height, ui.Get("ORANGE").AsColor());
                ui.Call("slash", 625, y, 16, height, ui.Get("ORANGE").AsColor());
            }
            else if (large || online)
            {
                ui.Call("slash", 73, y, 552, height, new Color("142433da"));
            }
            else
            {
                ui.Call("box", 89, y + height - 1.0, 510, 1, new Color("d3e0f632"));
            }
            string title = TITLES.GetValueOrDefault(id, id).AsString();
            string value = g.value(id);
            if (id == "Ride")
            {
                title = g.activity != 0 ? "Start event" : "Start ride";
            }
            if (id == "Rider 1" && g.layout == 0)
            {
                title = "Vehicle";
            }
            if (online)
            {
                ui.Call("txt", new Vector2(107, (float)(y + 47)), title.ToUpperInvariant(), 40, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
                ui.Call("txt", new Vector2(108, (float)(y + 81)), HINTS[id].AsString(), 20, chosen ? ui.Get("PAPER").AsColor() : ui.Get("DIM").AsColor());
                y += 119.0;
                continue;
            }
            double @base = y + height * .5 + (large ? 15.0 : 9.0);
            ui.Call("txt", new Vector2(107, (float)@base), title.ToUpperInvariant(), large ? 49 : 30, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
            if (!string.IsNullOrEmpty(value))
            {
                ui.Call("txt", new Vector2(586, (float)(@base - 1)), value, 22, chosen ? ui.Get("PAPER").AsColor() : ui.Get("CYAN").AsColor(), ui.Get("body").As<Font>(), 2);
            }
            else if (chosen && (id is "Single Player" or "Multiplayer" or "Settings" or "Workshop" or "Ride"))
            {
                ui.Call("txt", new Vector2(585, (float)@base), "›", large ? 53 : 33, ui.Get("PAPER").AsColor(), ui.Get("body").As<Font>(), 2);
            }
            y += height + (large ? 10.0 : 5.0);
        }
        string hint = HINTS.GetValueOrDefault(selected, "").AsString();
        if (selected is "Ride" or "Activity")
        {
            hint = ModePicker.explain(g, g.activity);
        }
        if (selected == "Drop zone" && g.activity == RideEvents.FREE)
        {
            hint = g.site >= CoastDrops.First ? CoastDrops.Guide[g.site - CoastDrops.First] : g.site == RideGame.PARK_START + Parks.WASH
                ? "Cross both channels or follow the dry bank around the wash."
                : "Try Heron Wash for mud and shallow water.";
        }
        if (page != "Multiplayer")
        {
            ui.Call("txt", new Vector2(87, (float)(s.Y - 112.0)), hint, 22, ui.Get("PAPER").AsColor(), ui.Get("body").As<Font>(), 0, 3);
        }
        string help = "A / Enter    Select";
        if (g.value(selected) != "" && selected != "Updates")
        {
            help += "        ←  →    Change";
        }
        if (!main)
        {
            help += "        B / Esc    Back";
        }
        ui.Call("txt", new Vector2(87, (float)(s.Y - 54.0)), help, 21, ui.Get("DIM").AsColor(), ui.Get("body").As<Font>(), 0, 3);
        if (page != "Multiplayer")
        {
            vehicle_info(ui, s, selected);
        }
    }

    public void vehicle_info(Node2D ui, Vector2 s, string selected)
    {
        RideGame g = ui.Get("game").As<RideGame>();
        string title = RideGame.RIDES[g.selection[0].AsInt32()].AsString();
        string detail = string.Format(CultureInfo.InvariantCulture, "{0} CR", g.@event.credits);
        if (page == "Split screen" || (page == "Ride setup" && g.layout != 0))
        {
            title += "    /    " + RideGame.RIDES[g.selection[1].AsInt32()].AsString();
        }
        if (selected == "Drop zone")
        {
            title = g.overview() >= 0 ? g.place_name(g.overview()) : g.value(selected);
            detail = string.Format(CultureInfo.InvariantCulture, "SEED   {0:D6}", g.world_seed);
        }
        else if (selected == "Tow rescue")
        {
            detail = g.rescue_best == 0 ? "FIRST ATTEMPT" : string.Format(CultureInfo.InvariantCulture, "{0} CLEARED     /     BEST   {1:F2} S", g.rescue_count, g.rescue_best);
        }
        else if (selected == "Activity" || ModePicker.activity(g, selected) >= 0)
        {
            int kind = selected == "Activity" || page == "Ride setup" ? g.activity : ModePicker.activity(g, selected);
            string key = RideEvents.record_key(kind);
            if (g.@event.records.ContainsKey(key))
            {
                detail = string.Format(CultureInfo.InvariantCulture, kind == RideEvents.STYLE ? "BEST   {0:F0} PTS" : "BEST   {0:F2} S", g.@event.records[key].AsDouble());
            }
        }
        ui.Call("txt", new Vector2((float)(s.X - 80.0), (float)(s.Y - 91.0)), title.ToUpperInvariant(), 38, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>(), 2, 4);
        ui.Call("txt", new Vector2((float)(s.X - 80.0), (float)(s.Y - 54.0)), detail, 22, ui.Get("CYAN").AsColor(), ui.Get("body").As<Font>(), 2, 3);
    }
}
