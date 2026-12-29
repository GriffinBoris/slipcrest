#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using System.Globalization;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    public GArray rows()
    {
        return RideMenu.rows(this);
    }

    public string value(string label)
    {
        if (prefs.open)
        {
            int idx = RidePreferences.LABELS.IndexOf(label);
            return idx >= 0 && idx < prefs.values.Count ? RidePreferences.LEVELS[idx].AsGodotArray()[prefs.values[idx].AsInt32()].AsString() : "";
        }
        if (session is RoomRide && label == ((RoomRide)session).rally.action(((RoomRide)session).room.you))
        {
            return ((RoomRide)session).rally.status(((RoomRide)session).room.you);
        }
        if (label == "Winch")
        {
            return tow.winding ? "Reeling" : "Off";
        }
        if (label == "Build slot" || Workshop.LABELS.Contains(label))
        {
            return pit.value(this, label);
        }
        if (TRIM.Contains(label))
        {
            int slot = TRIM.IndexOf(label);
            return FINISHES[slot].AsGodotArray()[trims[mechanic].AsGodotArray()[selection[mechanic].AsInt32()].AsGodotArray()[slot].AsInt32()].AsString();
        }
        if (PARTS.Contains(label))
        {
            int p = PARTS.IndexOf(label);
            return CHOICES[p].AsGodotArray()[builds[mechanic].AsGodotArray()[selection[mechanic].AsInt32()].AsGodotArray()[p].AsInt32()].AsString();
        }
        if (label == "Sandworms")
        {
            return worms ? "On" : "Off";
        }
        else if (label == "Vibration")
        {
            return VIBRATION_LABELS[vibration].AsString();
        }
        else if (label == "Map size")
        {
            return compact ? "Compact" : "Open";
        }
        else if (label == "Updates")
        {
            return updates.badge();
        }
        else if (label == "Swap vehicle" || label == "Swap P1" || label == "Swap P2")
        {
            return RIDES[swap_choices[label == "Swap P2" ? 1 : 0].AsInt32()].AsString();
        }
        else if (label == "Tow rescue")
        {
            return new GArray { "Pit • 30 ft", "Dunes • 90 ft", "Camp • 180 ft" }[rescue_length].AsString();
        }
        else if (label == "Activity")
        {
            return RideEvents.NAMES[activity].AsString();
        }
        else if (label == "Weather")
        {
            return WEATHER[weather].AsString();
        }
        else if (label == "Ghost")
        {
            return @event.visible_ghost ? "On" : "Off";
        }
        else if (label == "Dune seed")
        {
            return string.Format(CultureInfo.InvariantCulture, "{0:D6}", world_seed);
        }
        else if (label == "Rider")
        {
            return string.Format(CultureInfo.InvariantCulture, "Player {0}", mechanic + 1);
        }
        else if (label == "Vehicle")
        {
            return RIDES[selection[mechanic].AsInt32()].AsString();
        }
        else if (label == "Screen" || label == "Split")
        {
            return LAYOUTS[layout].AsString();
        }
        else if (label == "Rider 1")
        {
            return RIDES[selection[0].AsInt32()].AsString();
        }
        else if (label == "Rider 2")
        {
            return RIDES[selection[1].AsInt32()].AsString();
        }
        else if (label == "Drop zone")
        {
            if (activity == RideEvents.HERON) return "Heron Wash";
            if (activity == RideEvents.DRAG)
            {
                return "Salt Flats";
            }
            if (activity == RideEvents.CLIMB)
            {
                return "Wall Run";
            }
            if (activity == RideEvents.SPRINT)
            {
                return "Launch Valley";
            }
            if (activity == RideEvents.CUSTOM)
            {
                return "Saved course";
            }
            return place_name(site);
        }
        else if (label == "Air steering")
        {
            return air_assist ? "Assisted" : "Ballistic";
        }
        else if (label == "Graphics")
        {
            return high ? "High" : "Performance";
        }
        else if (label == "Shake")
        {
            return shake ? "On" : "Off";
        }
        else if (label == "Audio")
        {
            return audio_on ? "On" : "Off";
        }
        return "";
    }

    public void close_shop()
    {
        if (pit.lab || pit.log_open)
        {
            pit.edit(this, "Back to workshop", 0);
            return;
        }
        mode = RideGame.Mode.GARAGE;
        cursor = rows().IndexOf("Workshop");
        showcase();
        save_stats();
    }

    public void customize(string label, int direction)
    {
        if (pit.edit(this, label, direction))
        {
            return;
        }
        if (label == "Done")
        {
            close_shop();
            return;
        }
        if (label == "Rider")
        {
            mechanic = 1 - mechanic;
        }
        else if (label == "Vehicle")
        {
            selection[mechanic] = Mathf.PosMod(selection[mechanic].AsInt32() + direction, RIDES.Count);
        }
        else if (label == "Restore stock")
        {
            pit.reset(this);
            builds[mechanic].AsGodotArray()[selection[mechanic].AsInt32()] = new GArray { 0, 0, 0, 0, 0 };
            trims[mechanic].AsGodotArray()[selection[mechanic].AsInt32()] = new GArray { 0, 0, 0, 0 };
        }
        else if (label == "Walk around")
        {
            mode = RideGame.Mode.WALK;
            if (rigs.Count != 0)
            {
                rigs[0].As<VehicleRig>().test_travel = 0.0;
                rigs[0].As<VehicleRig>().sync();
            }
            bay.walk_start();
            return;
        }
        else if (label == "Badges")
        {
            int cost = (trophies + 1) * 300;
            if (trophies == 3)
            {
                notify_user("All three workshop trophies earned");
            }
            else if (@event.credits >= cost)
            {
                @event.credits -= cost;
                trophies += 1;
                bay.award(trophies);
                save_stats();
                notify_user("New trophy on the workshop shelf");
            }
            else
            {
                notify_user(string.Format(CultureInfo.InvariantCulture, "Earn {0} more credits from events", cost - @event.credits));
            }
            return;
        }
        else if (TRIM.Contains(label))
        {
            int slot = TRIM.IndexOf(label);
            GArray trim = trims[mechanic].AsGodotArray()[selection[mechanic].AsInt32()].AsGodotArray();
            trim[slot] = Mathf.PosMod(trim[slot].AsInt32() + direction, FINISHES[slot].AsGodotArray().Count);
        }
        else
        {
            int p = PARTS.IndexOf(label);
            GArray build = builds[mechanic].AsGodotArray()[selection[mechanic].AsInt32()].AsGodotArray();
            build[p] = Mathf.PosMod(build[p].AsInt32() + direction, CHOICES[p].AsGodotArray().Count);
        }
        showcase();
    }
}
