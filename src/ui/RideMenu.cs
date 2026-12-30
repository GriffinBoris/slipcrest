#nullable disable
using Godot;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

public partial class RideMenu : RefCounted
{
    internal readonly record struct Page(string Title, GArray Rows);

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
            return paused(g).Aggregate(new GArray(), (all, page) => all + page.Rows);
        }
        return g.home.catalog(g);
    }

    /// <summary>Resume and the map open the first page, and the way out closes
    /// it. Conditions of the desert and the device settings have their own.</summary>
    internal static List<Page> paused(RideGame g)
    {
        var room = g.session.playing ? g.session as RoomRide : null;
        bool building = g.@event.kind == RideEvents.BUILD;
        bool free = !g.session.playing && !g.training && g.@event.kind == RideEvents.FREE;
        var ride = new GArray { "Resume", "Desert map" };
        if (room != null)
        {
            ride += new GArray { "Teleport to rider", room.rally.action(room.room.you) };
            if (room.room.you == 1 && !room.room.listed) ride.Add("Save camp");
        }
        if (free && g.active == 2) ride += new GArray { "Swap P1", "Swap P2" };
        else if (free || g.session.playing) ride.Add("Swap vehicle");
        ride.Add(g.session.playing ? "Restart line" : g.training ? "Retry rescue" : building ? "Reset course" :
            g.@event.timed() ? "Retry event" : "Restart line");
        if (g.riders.Any(item => item.As<Machine>().wear)) ride.Add("Service vehicle");
        if (free && g.tow.attached) ride.Add("Winch");
        if (g.session.playing)
        {
            if (room != null) ride.Add("Sandworms");
            ride.Add("Leave ride");
            return [new("RIDE", ride), new("SETTINGS", Settings(g))];
        }

        if (g.training) ride.Add("Swap roles");
        else if (building) ride.Add("Save and race");
        else if (!g.@event.timed()) ride.Add("Mark start");
        else if (g.@event.is_race() && g.active == 1) ride.Add("Ghost");
        ride.Add("Replay / Photo");
        if (!free) ride.Add("Weather");
        ride.Add("Garage");
        List<Page> pages = [new("RIDE", ride)];
        if (free)
        {
            var desert = new GArray { "Weather", "Sandworms", "Map size" };
            if (g.active == 1) desert.Add(g.atlas.stranded != null ? "Cancel call" : "Recovery call");
            pages.Add(new("DESERT", desert));
        }
        pages.Add(new("SETTINGS", Settings(g)));
        return pages;
    }

    private static GArray Settings(RideGame g)
    {
        var list = new GArray { "Controls", "Preferences", "Graphics", "Vibration", "Shake", "Driving", "Air steering", "Audio", "Quit" };
        if (g.active == 2) list.Insert(0, "Split");
        return list;
    }

    // These leave the ride. The menu sets them apart from the other rows.
    public static bool exit(string label) => label is "Garage" or "Leave ride" or "Quit";
}
