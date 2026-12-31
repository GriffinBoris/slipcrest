#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Camera;
using Slipcrest.Input;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    // Controllers that dropped out under the loading cover. The steps there
    // change the mode, so the ride asks for a replacement once it can be seen.
    private readonly HashSet<int> _lost = [];

    private void ReportLost()
    {
        foreach (int id in _lost.ToArray()) device_changed(id, false);
        _lost.Clear();
    }

    public void device_changed(int id, bool connected)
    {
        controls.pad = connected || (controls.pad && Godot.Input.GetConnectedJoypads().Count > 0);
        if (loading)
        {
            if (connected) _lost.Remove(id);
            else _lost.Add(id);
            return;
        }
        if (!connected && id == hud_owner)
        {
            hud_owner = RideControls.NONE;
        }
        if (!connected && mode == RideGame.Mode.WALK && id == menu_pad)
        {
            mode = RideGame.Mode.SHOP;
            orbit_menu();
            return;
        }
        if (!connected && mode == RideGame.Mode.FRIEND && id == menu_pad)
        {
            garage();
            return;
        }
        if (connected || new GArray { RideGame.Mode.GARAGE, RideGame.Mode.SHOP, RideGame.Mode.WALK }.Contains(mode))
        {
            return;
        }
        if (mode == RideGame.Mode.JOIN || (mode == RideGame.Mode.HELP && from_mode == RideGame.Mode.GARAGE))
        {
            if (mode == RideGame.Mode.JOIN && id == controls.slots[0].AsInt32())
            {
                joining_rescue = false;
                garage();
            }
            return;
        }
        if (controls.slots.Contains(id))
        {
            controls.reconnect = controls.slots.IndexOf(id);
            controls.slots[controls.reconnect] = RideControls.NONE;
            pause_ride();
        }
    }

    public void stop_rumble()
    {
        for (int i = 0; i < active; i++)
        {
            feedback[i].As<ControllerFeedback>().Reset();
            if (!demo && controls.slots[i].AsInt32() >= 0)
            {
                Godot.Input.StopJoyVibration(controls.slots[i].AsInt32());
            }
        }
    }

    public void pause_ride()
    {
        if (session is RoomRide && ((RoomRide)session).watching != 0)
        {
            ((RoomRide)session).watching = 0;
            if (cameras.Count != 0)
            {
                cameras[0].As<ChaseCamera>().initialized = false;
            }
        }
        hud_owner = RideControls.NONE;
        if (mode == RideGame.Mode.REPLAY)
        {
            replay.close(this);
        }
        stop_rumble();
        hunt.freeze(true);
        if (life != null)
        {
            life.wings.StreamPaused = true;
        }
        if (session is RoomRide)
        {
            ((RoomRide)session).freeze_motors(true);
        }
        mode = RideGame.Mode.PAUSE;
        swap_choices = selection.Duplicate();
        cursor = 0;
        foreach (Variant engineValue in motors)
        {
            EngineSound engine = engineValue.As<EngineSound>();
            engine.set_frozen(true);
        }
        save_stats();
        if (!Interactive || training || session.playing || trails == null || !trails.BeginPause(sand.soil))
            save_tracks();
    }

    public void resume()
    {
        if (controls.reconnect >= 0)
        {
            return;
        }
        if (trails is { Pending: true }) save_tracks();
        prefs.open = false;
        atlas.open = false;
        mode = RideGame.Mode.RIDE;
        prefs.last_frame_us = (long)Time.GetTicksUsec();
        prefs.apply_scale(this);
        hunt.freeze(false);
        if (life != null)
        {
            life.wings.StreamPaused = false;
        }
        if (session is RoomRide)
        {
            ((RoomRide)session).freeze_motors(false);
        }
        foreach (Variant engineValue in motors)
        {
            EngineSound engine = engineValue.As<EngineSound>();
            engine.set_frozen(false);
        }
        // A map drop happens during input, before the next physics tick can
        // stream scenery at the new position.
        if (!loading && DistantTravel()) PrepareRide(null);
    }

    public override void _Input(InputEvent @event)
    {
        if (demo || loading)
        {
            return;
        }
        dispatch_input(@event);
    }

    public bool event_can_hunt()
    {
        return !training && @event.kind == RideEvents.FREE && (!session.playing || session is RoomRide);
    }

    public void toggle_hunt()
    {
        worms = !worms;
        if (new GArray { RideGame.Mode.RIDE, RideGame.Mode.PAUSE }.Contains(mode))
        {
            hunt.begin(this);
            if (session is RoomRide && !worms)
            {
                ((RoomRide)session).stop_worm();
            }
            if (mode == RideGame.Mode.RIDE)
            {
                notify_user("Sandworms    /    " + (worms ? "On" : "Off"));
            }
        }
        save_stats();
    }

    public void hold_hud(double dt)
    {
        if (hud_owner == RideControls.NONE)
        {
            return;
        }
        hud_seconds += dt;
        if (hud_seconds >= .85)
        {
            hud_owner = RideControls.NONE;
            toggle_hunt();
        }
    }

    public void dispatch_input(InputEvent @event)
    {
        if (mode == RideGame.Mode.HELP && controls.binds.capturing)
        {
            controls.binds.capture(@event);
            return;
        }
        if (mode == RideGame.Mode.FRIEND && @event is InputEventKey && @event.IsPressed() && !((InputEventKey)@event).Echo)
        {
            if (((InputEventKey)@event).Unicode >= 48 && ((InputEventKey)@event).Unicode <= 57)
            {
                lobby.digit((int)(((InputEventKey)@event).Unicode - 48));
                return;
            }
            if (((InputEventKey)@event).Keycode >= Key.Kp0 && ((InputEventKey)@event).Keycode <= Key.Kp9)
            {
                lobby.digit((int)(((InputEventKey)@event).Keycode - Key.Kp0));
                return;
            }
        }
        if (active == 1 && (mode == Mode.RIDE || (mode == Mode.PAUSE && !prefs.open &&
            controls.reconnect < 0 && session is not RoomRide { picking: true })) && controls.binds.driver.MapKey(@event))
        {
            if (mode == Mode.PAUSE && atlas.open) resume();
            else
            {
                if (mode == Mode.RIDE) pause_ride();
                cursor = rows().IndexOf("Island map");
                atlas.show(this);
            }
            return;
        }
        if (mode == RideGame.Mode.RIDE && hud_owner != RideControls.NONE && controls.released_hud(@event, hud_owner))
        {
            hud_owner = RideControls.NONE;
            hud = !hud;
            return;
        }
        GArray e = mode == RideGame.Mode.RIDE ? controls.ride_event(@event, active == 1) : controls.@event(@event);
        if (mode == RideGame.Mode.RIDE && e[1].AsString() == "hud" && event_can_hunt())
        {
            if (hud_owner == RideControls.NONE && (active == 1 || controls.slots.Contains(e[0])))
            {
                hud_owner = e[0].AsInt32();
                hud_seconds = 0.0;
            }
            return;
        }
        press(e[0].AsInt32(), e[1].AsString());
    }
}
