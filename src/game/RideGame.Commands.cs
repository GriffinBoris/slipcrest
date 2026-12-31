#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Camera;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    public void press(int id, string cmd)
    {
        if (string.IsNullOrEmpty(cmd))
        {
            return;
        }
        controls.pad = id >= 0;
        MenuSound(cmd);
        if (cmd == "fullscreen")
        {
            GetWindow().Mode = GetWindow().Mode == Window.ModeEnum.Windowed ? Window.ModeEnum.Fullscreen : Window.ModeEnum.Windowed;
            return;
        }
        if (mode == RideGame.Mode.GARAGE && (updates.opened || updates.locked()))
        {
            var updateAction = updates.press(id < 0 && cmd == "pause" ? "back" : cmd);
            if (updateAction == "quit")
            {
                shutdown();
            }
            else if (updateAction == "restart")
            {
                if (save_stats() && save_tracks())
                {
                    shutdown(GameUpdates.RESTART);
                }
                else
                {
                    updates.error = "Couldn’t save your ride. Free some space and try again.";
                }
            }
            return;
        }
        if (atlas.choosing)
        {
            ChooseStart(cmd);
            return;
        }
        if (mode == RideGame.Mode.FRIEND)
        {
            HandleLobbyInput(id, cmd);
            return;
        }
        if (mode == RideGame.Mode.REPLAY)
        {
            replay.press(this, cmd);
            return;
        }
        if (mode == RideGame.Mode.WALK)
        {
            if (cmd is "pause" or "back" or "ok")
            {
                mode = RideGame.Mode.SHOP;
                orbit_menu();
            }
            return;
        }
        if (mode == RideGame.Mode.RIDE)
        {
            HandleRideInput(id, cmd);
            return;
        }
        if (mode == RideGame.Mode.JOIN)
        {
            if (cmd is "back" or "pause")
            {
                joining_rescue = false;
                mode = RideGame.Mode.GARAGE;
            }
            else if (cmd == "ok" && id != controls.slots[0].AsInt32())
            {
                controls.slots[1] = id;
                launch();
            }
            return;
        }
        if (mode == RideGame.Mode.HELP)
        {
            if (cmd is "pause" or "back")
            {
                mode = from_mode;
            }
            else
            {
                controls.binds.navigate(cmd);
            }
            return;
        }
        if (mode == RideGame.Mode.PAUSE && controls.reconnect >= 0)
        {
            int held = controls.slots.IndexOf(id);
            if (cmd == "ok" && (held < 0 || held == controls.reconnect))
            {
                controls.slots[controls.reconnect] = id;
                controls.reconnect = active == 2 ? controls.slots.IndexOf(RideControls.NONE) : -1;
                resume();
            }
            else if (cmd == "back")
            {
                garage();
            }
            return;
        }
        if (mode == RideGame.Mode.PAUSE && atlas.open)
        {
            atlas.press(this, cmd);
            return;
        }
        if (mode == RideGame.Mode.PAUSE && session is RoomRide && ((RoomRide)session).picking)
        {
            ((RoomRide)session).pick(this, cmd);
            return;
        }
        cursor = Math.Clamp(cursor, 0, rows().Count - 1);
        if (mode == RideGame.Mode.GARAGE && !prefs.open && home.press(this, cmd))
        {
            return;
        }
        if (cmd is "prev_tab" or "next_tab")
        {
            prefs.tab(this, cmd);
            return;
        }
        if (prefs.open)
        {
            prefs.press(this, cmd);
            return;
        }
        GArray list = rows();
        if (cmd == "up" || cmd == "down")
        {
            string previous_label = list[cursor].AsString();
            // Up from Resume reaches the exit, even in a room. Only tab
            // commands change pages while paused.
            var (first, end) = mode == Mode.PAUSE ? prefs.Bounds(this, list) : new Vector2I(0, list.Count);
            cursor = first + Mathf.PosMod(cursor - first + (cmd == "down" ? 1 : -1), end - first);
            if (mode == RideGame.Mode.GARAGE && new GArray { previous_label, list[cursor] }.Contains("Tow rescue"))
            {
                showcase();
            }
            return;
        }
        if (cmd == "pause" || cmd == "back")
        {
            if (mode == RideGame.Mode.SHOP)
            {
                close_shop();
            }
            else if (mode == RideGame.Mode.PAUSE)
            {
                resume();
            }
            else
            {
                bool preview_pair = list[cursor].AsString() == "Tow rescue";
                cursor = 0;
                if (preview_pair)
                {
                    showcase();
                }
            }
            return;
        }
        int d = cmd == "left" ? -1 : 1;
        string label = list[cursor].AsString();
        if (mode == RideGame.Mode.GARAGE && home.picking() && RideEvents.NAMES.Contains(label))
        {
            label = "Ride";
        }
        if (!(cmd is "left" or "right" or "ok"))
        {
            return;
        }
        if (value(label) == "" && cmd != "ok")
        {
            return;
        }
        if (mode == RideGame.Mode.PAUSE && session is RoomRide && label == ((RoomRide)session).rally.action(((RoomRide)session).room.you))
        {
            ((RoomRide)session).rally.press(this, cmd);
            return;
        }
        if (mode == RideGame.Mode.SHOP)
        {
            menu_pad = id;
            customize(label, d);
            return;
        }
        HandleMenuChoice(id, cmd, label, d);
    }

    // The start follows the map while it is open, so the garage camera can
    // show each place. Backing out returns the one the rider came in with.
    private void ChooseStart(string cmd)
    {
        bool chosen = atlas.PressStart(cmd);
        if (mode == Mode.FRIEND)
        {
            lobby.ChooseStart(atlas.Start);
            if (chosen) lobby.choice = 0;
            return;
        }
        site = atlas.Start;
        if (chosen) cursor = rows().IndexOf("Ride");
    }

    private void HandleLobbyInput(int id, string cmd)
    {
        if (id == menu_pad || id < 0 || (cmd is "back" or "pause"))
        {
            string action = lobby.press(cmd);
            if (action == "start")
            {
                atlas.ChooseStart(this, lobby.zone, false);
                return;
            }
            if ((action is "join" or "host" or "public" or "browse" or "camp") && lobby.online() && updates.online_check_due())
            {
                garage();
                updates.check(true);
                return;
            }
            if ((action is "join" or "host" or "public" or "browse" or "camp") && lobby.state != "browse")
            {
                session.link.stop();
                session = lobby.group() ? new RoomRide() : new FriendRide();
                if (session is RoomRide)
                {
                    ((RoomRide)session).room.endpoint = room_endpoint;
                }
            }
            session.press(this, action);
            if (action == "cancel")
            {
                session = new FriendRide();
            }
        }
    }

    private void HandleRideInput(int id, string cmd)
    {
        int idx = controls.slots.IndexOf(id);
        if (cmd == "pause")
        {
            pause_ride();
        }
        else if (session is RoomRide && ((RoomRide)session).watching != 0)
        {
            return;
        }
        else if (cmd == "hud")
        {
            hud = !hud;
        }
        else if (idx >= 0 && idx < active)
        {
            if (session is RoomRide && session.playing && (cmd is "gate" or "undo"))
            {
                if (((RoomRide)session).rally.marking && ((RoomRide)session).rally.kind == Rally.COURSE && cmd == "gate")
                {
                    ((RoomRide)session).rally.extra.mark(this, ((RoomRide)session).rally);
                }
                else if (((RoomRide)session).rally.marking && cmd == "undo" && ((RoomRide)session).rally.extra.flags.Length != 0)
                {
                    ((RoomRide)session).rally.run.UndoGate();
                    notify_user("Last gate removed");
                }
                else if (((RoomRide)session).rally.marking && cmd == "gate")
                {
                    ((RoomRide)session).rally.place(this);
                }
                else if (((RoomRide)session).rally.marking)
                {
                    ((RoomRide)session).rally.clear();
                    notify_user("Start removed");
                }
                return;
            }
            if (session.playing && (cmd is "tow" or "shift_up" or "shift_down"))
            {
                session.command(this, cmd);
                return;
            }
            if ((cmd is "shift_up" or "shift_down") && @event.countdown <= 0.0)
            {
                riders[idx].As<Machine>().shift(cmd == "shift_up" ? 1 : -1);
            }
            if (@event.kind == RideEvents.BUILD && idx == 0)
            {
                if (cmd == "gate" && riders[0].As<Machine>().disabled <= 0.0)
                {
                    Vector3 p = riders[0].As<Machine>().p;
                    notify_user(@event.place(new Vector2(p.X, p.Z), sand));
                }
                else if (cmd == "undo" || cmd == "back")
                {
                    notify_user(@event.undo());
                }
            }
            if (cmd == "tow" && !@event.timed())
            {
                string msg = tow.toggle(atlas.stranded != null ? new GArray { riders[0].As<Machine>(), atlas.stranded } : riders, idx);
                if (!training || !tow.attached)
                {
                    notify_user(msg);
                }
                else
                {
                    status_time = 0.0;
                }
            }
            if (cmd == "reset" && @event.countdown <= 0.0)
            {
                recover(idx);
            }
            if (cmd == "cam" && !(cameras.Count == 0))
            {
                cameras[idx].As<ChaseCamera>().mode = (cameras[idx].As<ChaseCamera>().mode + 1) % 3;
            }
        }
    }
}
