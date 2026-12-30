#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Camera;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    public void launch() => launch(0);
    public void launch(int driver)
    {
        if (!Interactive || mode is Mode.RIDE or Mode.PAUSE)
        {
            BuildRide(driver);
            if (DistantTravel()) PrepareRide(null);
            else update_scene(1.0 / 60.0);
            return;
        }
        // The network handshake installs the other riders as soon as launch
        // returns. Keep the local body available while the views are warming.
        if (session.playing) BuildRide(driver);
        PrepareRide(session.playing ? null : driver);
    }

    private void BuildRide(int driver)
    {
        clear();
        if (joining_rescue)
        {
            joining_rescue = false;
            return_layout = layout;
            layout = Math.Max(layout, 1);
            training = true;
            free_world = sand;
            switch_world(new Sand());
        }
        if (training)
        {
            // Each attempt has its own fresh pit. Never cut into a free ride.
            if (sand.clock > 0.0 || !(sand.tiles.Count == 0))
            {
                sand.Reset();
            }
            Vector2 start = Places.Get(rescue_length switch { 1 => Places.Sea, 2 => Places.Mirage, _ => Places.Launch }).At;
            rescue.Reset(driver, sand.soil, start, rescue_length);
        }
        else if (site == MARKED)
        {
            markers = saved_marks.Duplicate(true);
        }
        if (fields.Count > 0) fields[0].As<GroundMesh>().plants.Preview = null;
        mode = RideGame.Mode.RIDE;
        // Cold shaders can block the first draw for seconds. Let the new views
        // render before starting buffers that need refilling on the main thread.
        sound_start_frame = Engine.GetFramesDrawn() + 2;
        active = layout == 0 ? 1 : 2;
        if (!training)
        {
            Vector2 at = start_at(site);
            area_center = OpenRoom ? Vector2.Zero : at;
            double angle = markers.Count != 0 ? markers[0].AsGodotArray()[1].AsDouble() : Places.Get(site).Heading;
            if (activity == RideEvents.CUSTOM && @event.saved_course.Length == 0)
            {
                activity = RideEvents.BUILD;
            }
            if (activity == RideEvents.FOLLOW && active < 2)
            {
                activity = RideEvents.FREE;
            }
            @event.prepare(activity, at, angle, sand, active);
            if (@event.is_race()) area_center = @event.origin;
            @event.load_ghost(event_profile, sand);
        }
        desert.begin_dusk();
        prefs.RideShortShadows = prefs.scale < RidePreferences.FULL;
        resize();
        for (int i = 0; i < active; i++)
        {
            if (training)
            {
                create_player(i, rescue.Spawn(i), 0.0);
                if (i != driver)
                {
                    riders[i].As<Machine>().bury_for_rescue();
                }
            }
            else if (@event.is_race() || @event.kind == RideEvents.BUILD)
            {
                double offset = active == 2 ? (i == 0 ? 2.25 : -2.25) : 0.0;
                double angle = @event.direction;
                create_player(i, @event.origin + new Vector2((float)Math.Cos(angle), (float)(-Math.Sin(angle))) * (float)offset, angle);
            }
            else if (markers.Count != 0)
            {
                create_player(i, markers[i].AsGodotArray()[0].AsVector2(), markers[i].AsGodotArray()[1].AsDouble());
            }
            else
            {
                double across = active == 2 ? (i == 0 ? 1 : -1) * 1.86 : 0.0;
                float yaw = Places.Get(site).Heading;
                create_player(i, Places.Lane(start_at(site), yaw, (float)across), yaw);
            }
        }
        desert.conditions(weather, 0.0, riders);
        if (outposts != null)
        {
            outposts.salvage(this);
        }
        status_time = 0.0;
        hunt.begin(this);
        save_stats();
    }

    public void recover(int i) => recover(i, false);
    public void recover(int i, bool start)
    {
        // Whoever is down gets up where they lie. Unlike a recovery that ends
        // neither a race nor a trail. A finished event starts over instead.
        bool over = !session.playing && (training || (@event.timed() && @event.ended));
        if (!start && !over && riders[i].As<Machine>().disabled > 0.0)
        {
            if (session.playing)
            {
                session.command(this, "reset");
            }
            else
            {
                riders[i].As<Machine>().get_up();
            }
            return;
        }
        hunt.reset(i);
        atlas.CancelTrail(i);
        if (session.playing)
        {
            session.command(this, start ? "restart" : "reset");
            return;
        }
        tow.release();
        if (@event.timed() && @event.ended)
        {
            launch();
            return;
        }
        if (training)
        {
            launch(rescue.driver);
            return;
        }
        if (@event.kind == RideEvents.HERON)
        {
            var run = @event.run[i];
            if (run.finished > 0) return;
            var point = run.Fork.Recover(start, active == 1 ? 0 : i == 0 ? 2.25f : -2.25f);
            run.next = run.Fork.Next;
            riders[i].As<Machine>().spawn(point);
        }
        else if (start && markers.Count != 0)
        {
            riders[i].As<Machine>().spawn(markers[i].AsGodotArray()[0].AsVector2(), markers[i].AsGodotArray()[1].AsDouble());
        }
        else if (start && atlas.Drop.HasValue)
        {
            atlas.Place(riders[i].As<Machine>(), i, active);
        }
        else if (start)
        {
            float yaw = Places.Get(site).Heading;
            riders[i].As<Machine>().spawn(Places.Lane(start_at(site), yaw, active == 2 ? (i == 0 ? 1.86f : -1.86f) : 0), yaw);
        }
        else
        {
            riders[i].As<Machine>().recover();
        }
        Vector3 p = riders[i].As<Machine>().p;
        @event.recover(i, new Vector2(p.X, p.Z));
        replay.discontinuity();
        clear_fall(i);
        if (!(cameras.Count == 0))
        {
            cameras[i].As<ChaseCamera>().initialized = false;
        }
    }

    public void notify_user(string msg)
    {
        status = msg;
        status_time = 1.8;
    }

    // Once for each storm, as its wall comes within half a minute.
    private void WarnOfStorm()
    {
        double due = sand.soil.Front.Due(riders[0].As<Machine>().p);
        if (due is < 30 and > 20 && _stormDue >= 30 && mode == RideGame.Mode.RIDE)
        {
            notify_user("Sandstorm    /    30 seconds away");
            status_time = 4;
        }
        _stormDue = due;
    }

    private double _stormDue;
}
