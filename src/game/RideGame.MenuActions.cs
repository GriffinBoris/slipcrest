#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Camera;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    private void HandleMenuChoice(int id, string cmd, string label, int d)
    {
        if (label == "Delivery route" || label == "Red Basin MX" || label == "Parks & games" || label == "Online events")
        {
            // Always enter through the garage update check. The district has
            // its own workshop and never replaces a free-ride terrain save.
            if (mode != RideGame.Mode.GARAGE || demo || cmd != "ok" || GetTree().CurrentScene != this)
            {
                return;
            }
            if (!save_stats())
            {
                notify_user("Could not save the garage");
                return;
            }
            SceneTree tree = GetTree();
            tree.SetMeta("copper_input", id);
            tree.SetMeta("copper_start", label);
            if (tree.ChangeSceneToFile("res://src/dune_light.tscn") != Error.Ok)
            {
                tree.RemoveMeta("copper_input");
                tree.RemoveMeta("copper_start");
                notify_user("Could not open the ride");
            }
        }
        else if (label == "Desert map")
        {
            atlas.show(this);
        }
        else if (label == "Recovery call" || label == "Cancel call")
        {
            atlas.dispatch(this);
        }
        else if (label == "Winch")
        {
            tow.winding = !tow.winding;
            resume();
        }
        else if (label == "Preferences")
        {
            prefs.open = true;
            prefs.previous = cursor;
            cursor = 0;
        }
        else if (label == "Save camp")
        {
            notify_user(((RoomRide)session).camp.save(this) ? "Camp saved   /   Reopen in Online free ride" : "Could not save camp");
        }
        else if (label == "Service vehicle")
        {
            if (riders.Any(item => new Func<Machine, bool>((m) => { return m.wear && (m.v.Length() > 1.3 || m.disabled > 0.0); })(item.As<Machine>())))
            {
                notify_user("Stop below 3 mph to service");
            }
            else
            {
                foreach (Variant mValue in riders)
                {
                    Machine m = mValue.As<Machine>();
                    m.service();
                }
                notify_user("Service complete");
            }
        }
        else if (label == "Swap vehicle" || label == "Swap P1" || label == "Swap P2")
        {
            int slot = label == "Swap P2" ? 1 : 0;
            if (cmd == "ok")
            {
                swap_vehicle(slot);
            }
            else
            {
                swap_choices[slot] = Mathf.PosMod(swap_choices[slot].AsInt32() + d, RIDES.Count);
            }
        }
        else if (label == "Updates")
        {
            if (cmd == "ok")
            {
                updates.show();
            }
        }
        else if (label == "Ride with friend")
        {
            var camp = RoomCamp.read_world(this);
            bool wash = RoomLink.SupportsWash(room_endpoint);
            lobby = new FriendLobby
            {
                has_camp = camp.Length != 0 && (camp[4] != Parks.WashDrop || wash),
                dry_launch = site == Parks.WashDrop && !wash,
                coastal_launch = site >= CoastDrops.First && site < CoastDrops.First + CoastDrops.Count
            };
            lobby.addresses = new GArray { FriendLobby.INTERNET, FriendLobby.DIRECT } + FriendLink.addresses();
            menu_pad = id;
            mode = RideGame.Mode.FRIEND;
        }
        else if (label == "Replay / Photo")
        {
            mode = RideGame.Mode.REPLAY;
            replay.open(this, id);
        }
        else if (label == "Activity")
        {
            activity = Mathf.PosMod(activity + d, RideEvents.NAMES.Count);
            while ((activity == RideEvents.CUSTOM && !@event.worlds.ContainsKey(world_seed)) || (activity == RideEvents.FOLLOW && layout == 0))
            {
                activity = Mathf.PosMod(activity + d, RideEvents.NAMES.Count);
            }
        }
        else if (label == "Weather")
        {
            weather = Mathf.PosMod(weather + d, WEATHER.Count);
            desert.begin_dusk();
            desert.conditions(weather, 0.0, riders);
            foreach (Variant rigValue in rigs)
            {
                VehicleRig rig = rigValue.As<VehicleRig>();
                rig.headlights(desert.lamp_needed);
            }
        }
        else if (label == "Ghost")
        {
            @event.visible_ghost = !@event.visible_ghost;
            if (@event.ghost != null)
            {
                @event.ghost.Visible = false;
            }
            notify_user("Change applies on retry");
        }
        else if (label == "Save and race")
        {
            if (!@event.save_course())
            {
                notify_user("Place at least two gates before saving");
                return;
            }
            activity = RideEvents.CUSTOM;
            launch();
        }
        else if (label == "Retry event" || label == "Reset course")
        {
            launch();
        }
        else if (label == "Workshop")
        {
            pit.lab = false;
            pit.log_open = false;
            mode = RideGame.Mode.SHOP;
            mechanic = 0;
            cursor = layout != 0 ? 0 : 1;
            showcase();
        }
        else if (label == "Dune seed")
        {
            save_tracks();
            world_seed = cmd != "ok" ? Mathf.PosMod(world_seed + d, 1000000) : GD.RandRange(1, 999999);
            sand.reseed(world_seed);
            if (activity == RideEvents.CUSTOM)
            {
                activity = RideEvents.FREE;
            }
            restore_tracks();
            wild = Drops.scout(sand);
            site = Drops.WILD;
            showcase();
            save_stats();
        }
        else if (label == "Ride" || label == "Tow rescue")
        {
            if (label == "Tow rescue" && cmd != "ok")
            {
                rescue_length = Mathf.PosMod(rescue_length + d, 3);
                rescue_best = rescue_times[rescue_length].AsDouble();
                showcase();
                return;
            }
            joining_rescue = label == "Tow rescue";
            controls.slots[0] = id;
            if (layout != 0 || joining_rescue)
            {
                mode = RideGame.Mode.JOIN;
            }
            else
            {
                launch();
            }
        }
        else if (label == "Screen")
        {
            layout = (home.page is "Split screen" or "Ride setup") && layout != 0 ? 3 - layout : Mathf.PosMod(layout + d, 3);
            if (layout == 0 && activity == RideEvents.FOLLOW)
            {
                activity = RideEvents.FREE;
            }
            if (site == MARKED && !marked_available())
            {
                site = 0;
            }
            showcase();
        }
        else if (label == "Rider 1" || label == "Rider 2")
        {
            int n = label[^1] - '1';
            selection[n] = Mathf.PosMod(selection[n].AsInt32() + d, RIDES.Count);
            showcase();
        }
        else if (label == "Drop zone")
        {
            if (RideEvents.FixedCourse(activity))
            {
                notify_user("Fixed course   •   Choose Free ride to change the drop zone");
                return;
            }
            GArray choices = ToValues(Enumerable.Range(0, CoastDrops.First).ToArray());
            for (int k = 0; k < CoastDrops.Count; k++) choices.Insert(1 + k, CoastDrops.First + k);
            if (!marked_available())
            {
                choices.Remove(MARKED);
            }
            else
            {
                choices.Remove(MARKED);
                choices.Add(MARKED);
            }
            site = choices[Mathf.PosMod(choices.IndexOf(site) + d, choices.Count)].AsInt32();
        }
        else if (label == "Controls")
        {
            controls.binds.begin(id);
            from_mode = mode;
            mode = RideGame.Mode.HELP;
        }
        else if (label == "Sandworms")
        {
            toggle_hunt();
        }
        else if (label == "Vibration")
        {
            stop_rumble();
            vibration = Mathf.PosMod(vibration + d, VIBRATION_LABELS.Count);
            save_stats();
        }
        else if (label == "Map size")
        {
            compact = !compact;
            if (compact)
            {
                area_center = new Vector2(riders[0].As<Machine>().p.X, riders[0].As<Machine>().p.Z);
            }
        }
        else if (label == "Teleport to rider")
        {
            if (session is RoomRide)
            {
                ((RoomRide)session).picking = true;
                ((RoomRide)session).target = ((RoomRide)session).peers.Count != 0 ? new GArray(((RoomRide)session).peers.Keys)[0].AsInt32() : 0;
            }
        }
        else if (label == "Resume")
        {
            resume();
        }
        else if (label == "Mark start")
        {
            foreach (Variant mValue in riders)
            {
                Machine m = mValue.As<Machine>();
                if (!m.grounded || m.disabled > 0 || (!m.parked && m.wheels.Any(item => new Func<Tire, bool>((w) => { return !w.contact; })(item.As<Tire>()))))
                {
                    notify_user(active == 1 ? "Land both wheels before marking the start" : "Both riders must be on the ground");
                    return;
                }
            }
            markers.Clear();
            foreach (Variant mValue in riders)
            {
                Machine m = mValue.As<Machine>();
                // spawn() takes the ground contact below the center of mass.
                // Saving the center itself shifts the start downhill on each retry.
                Vector3 foot = m.p - m.basis.Y * (float)m.com;
                markers.Add(new GArray { new Vector2(foot.X, foot.Z), Math.Atan2(m.basis.Z.X, m.basis.Z.Z) });
            }
            saved_marks = markers.Duplicate(true);
            save_tracks();
            notify_user("Start marked  •  Find it under Drop zone");
            resume();
        }
        else if (label == "Retry rescue" || label == "Swap roles")
        {
            launch(label == "Swap roles" ? 1 - rescue.driver : rescue.driver);
        }
        else if (label == "Restart line")
        {
            for (int i = 0; i < active; i++)
            {
                recover(i, true);
            }
            resume();
        }
        else if (label == "Garage" || label == "Leave ride")
        {
            garage();
        }
        else if (label == "Split")
        {
            layout = 3 - layout;
            resize();
        }
        else if (label == "Air steering")
        {
            air_assist = !air_assist;
            foreach (Variant mValue in riders)
            {
                Machine m = mValue.As<Machine>();
                m.air_assist = air_assist;
            }
        }
        else if (label == "Graphics")
        {
            high = !high;
            desert.quality(high);
            resize();
        }
        else if (label == "Audio")
        {
            audio_on = !audio_on;
        }
        else if (label == "Shake")
        {
            shake = !shake;
            foreach (Variant cValue in cameras)
            {
                ChaseCamera c = cValue.As<ChaseCamera>();
                c.shake = shake;
            }
        }
        else if (label == "Quit")
        {
            shutdown();
        }
    }
}
