#nullable disable
using Godot;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

public partial class RideMenu : RefCounted
{
    // Menu order is shared by keyboard, controller navigation and the overlay.
    public static readonly GArray RIDE_SETTINGS = new GArray { "Air steering", "Graphics", "Shake", "Vibration", "Audio", "Controls", "Preferences", "Quit" };

    public static GArray rows(RideGame g)
    {
        if (g.prefs.open)
        {
            return RidePreferences.LABELS;
        }
        if (g.mode == RideGame.Mode.SHOP)
        {
            if (g.pit.lab)
            {
                return Workshop.LABELS + new GArray { "Back to workshop" };
            }
            if (g.pit.log_open)
            {
                return new GArray { "Back to workshop" };
            }
            GArray parts = g.layout != 0 ? new GArray { "Rider" } : new GArray();
            return parts + new GArray { "Vehicle" } + RideGame.PARTS + RideGame.TRIM + new GArray { "Build slot", "Performance lab", "Rider log", "Walk around", "Badges", "Restore stock", "Done" };
        }
        if (g.mode == RideGame.Mode.PAUSE)
        {
            return paused(g) + RIDE_SETTINGS;
        }
        return g.home.catalog(g);
    }

    public static GArray paused(RideGame g)
    {
        GArray list = new GArray { "Resume" };
        GArray service = g.riders.Any(item => new Func<Machine, bool>((m) => { return m.wear; })(item.As<Machine>())) ? new GArray { "Service vehicle" } : new GArray();
        if (g.session.playing)
        {
            if (g.session is RoomRide)
            {
                RoomLink room = ((RoomRide)g.session).room;
                list += new GArray { "Teleport to rider", ((RoomRide)g.session).rally.action(room.you), "Desert map", "Sandworms" };
                if (room.you == 1 && !room.listed)
                {
                    service.Add("Save camp");
                }
            }
            return list + service + new GArray { "Swap vehicle", "Restart line", "Leave ride" };
        }
        if (!g.training && g.@event.kind == RideEvents.FREE)
        {
            list += g.active == 2 ? new GArray { "Swap P1", "Swap P2" } : new GArray { "Swap vehicle" };
        }
        list += new GArray { "Restart line", "Garage" } + service;
        if (g.active == 2)
        {
            list.Add("Split");
        }
        if (g.training)
        {
            list[1] = "Retry rescue";
            list.Add("Swap roles");
        }
        else if (g.@event.kind == RideEvents.BUILD)
        {
            list[1] = "Reset course";
            list.Add("Save and race");
        }
        else if (g.@event.timed())
        {
            list[1] = "Retry event";
            if (g.@event.is_race() && g.active == 1)
            {
                list.Add("Ghost");
            }
        }
        else
        {
            list.Add("Mark start");
            if (g.@event.kind == RideEvents.FREE)
            {
                list += new GArray { "Map size", "Sandworms", "Desert map" };
                if (g.active == 1)
                {
                    list.Add(g.atlas.stranded != null ? "Cancel call" : "Recovery call");
                }
                if (g.tow.attached)
                {
                    list.Add("Winch");
                }
            }
        }
        return list + new GArray { "Replay / Photo", "Weather" };
    }
}
