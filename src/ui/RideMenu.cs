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
        var list = new GArray { "Resume", "Desert map" };
        bool wear = g.riders.Any(item => item.As<Machine>().wear);
        if (g.session.playing)
        {
            if (g.session is RoomRide room)
            {
                list += new GArray { "Teleport to rider", room.rally.action(room.room.you), "Sandworms" };
                if (room.room.you == 1 && !room.room.listed) list.Add("Save camp");
            }
            if (wear) list.Add("Service vehicle");
            return list + new GArray { "Swap vehicle", "Restart line", "Leave ride" };
        }

        bool free = !g.training && g.@event.kind == RideEvents.FREE;
        if (free)
        {
            list += g.active == 2 ? new GArray { "Swap P1", "Swap P2" } : new GArray { "Swap vehicle" };
        }
        list.Add(g.training ? "Retry rescue" : g.@event.kind == RideEvents.BUILD ? "Reset course" :
            g.@event.timed() ? "Retry event" : "Restart line");
        if (wear) list.Add("Service vehicle");
        if (g.active == 2) list.Add("Split");
        if (g.training) list.Add("Swap roles");
        else if (g.@event.kind == RideEvents.BUILD) list.Add("Save and race");
        else if (g.@event.timed())
        {
            if (g.@event.is_race() && g.active == 1) list.Add("Ghost");
        }
        else
        {
            list.Add("Mark start");
            if (free)
            {
                list += new GArray { "Map size", "Sandworms" };
                if (g.active == 1) list.Add(g.atlas.stranded != null ? "Cancel call" : "Recovery call");
                if (g.tow.attached) list.Add("Winch");
            }
        }
        return list + new GArray { "Replay / Photo", "Weather", "Garage" };
    }
}
