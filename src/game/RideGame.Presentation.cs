#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Camera;
using Slipcrest.Rendering.Effects;
using Slipcrest.Rendering.Vehicles;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    public void update_scene(double dt)
    {
        if (views.Count == 0)
        {
            return;
        }
        // Launch draws the first local frame before FriendRide adds the partner.
        bool guest = session.playing && !session.link.hosting && session.remote != null;
        if (guest)
        {
            session.prediction.present(session.pair(this));
        }
        desert.shimmer = shake;
        desert.conditions(weather, dt, riders);
        if (weather == DesertSky.CYCLE)
        {
            foreach (Variant rigValue in rigs)
            {
                VehicleRig rig = rigValue.As<VehicleRig>();
                rig.headlights(desert.lamp_needed);
            }
        }
        @event.sync(riders[0].As<Machine>().p);
        @event.ForkWind(sand.wind_frame, shake);
        if (training)
        {
            rescue.Sync(sand.clock);
        }
        if (tow.attached)
        {
            tow.sync(atlas.stranded != null ? new GArray { riders[0].As<Machine>(), atlas.stranded } : (session.playing ? session.pair(this) : riders));
        }
        if (atlas.harness != null)
        {
            atlas.harness.sync();
        }
        bool watching = session is RoomRide && ((RoomRide)session).watching != 0 && ((RoomRide)session).peers.ContainsKey(((RoomRide)session).watching);
        _wash?.Sync(this, watching);
        slough.sync(sand, riders, dt);
        hunt.render(this);
        if (life != null && !training && @event.kind == RideEvents.FREE)
        {
            life.sync(this);
        }
        for (int i = 0; i < active; i++)
        {
            Machine m = riders[i].As<Machine>();
            var rig = rigs[i].As<VehicleRig>();
            var fall = falls[i].As<Tumble>();
            var plume = plumes[i].As<WheelSpray>();
            var motor = motors[i].As<EngineSound>();
            rig.sync(dt);
            // A guest replays ticks, so its mud keeps display time instead.
            if (guest) m.physics.Weather(m.sand.soil, dt);
            rig.wear(m.physics);
            if (fall != null)
            {
                fall.Pose(rig.stance);
            }
            plume.Detail(prefs.light_spray || watching);
            plume.Sync(m.physics, m.sand.soil, m.sand.revision, dt, true);
            if (motor.players.Count == 0 && Engine.GetFramesDrawn() >= sound_start_frame)
            {
                motor.setup(m.kind, active == 2 ? i : -1);
            }
            motor.mix_engine(m, dt, audio_on && !loading);
            if (watching)
            {
                Machine remote = ((RoomRide)session).focus(this);
                fields[i].As<GroundMesh>().sync(remote.p);
                cameras[i].As<ChaseCamera>().Follow(remote.physics, remote.sand.soil, dt, Vector2.Zero, false, null, null);
                continue;
            }
            fields[i].As<GroundMesh>().sync(fall != null ? fall.Center() : m.p);
            Machine partner = atlas.stranded != null && tow.attached ? atlas.stranded : (training || tow.attached ? (session.playing ? session.remote : riders[1 - i].As<Machine>()) : null);
            var look = Look[i];
            cameras[i].As<ChaseCamera>().Follow(m.physics, m.sand.soil, dt, look.Pan, look.Rear, fall, partner != null ? partner.physics : null);
        }
        _ocean?.Sync(this, sand.clock);
        rear_view.sync(this, dt, watching);
        if (session.playing && (session.remote != null || session is RoomRide))
        {
            session.render(this, dt);
        }
        // Update only after both front ends and wheel carriers have moved.
        DesertMap scenery = life != null && !training && @event.kind == RideEvents.FREE ? landscape : null;
        for (int i = 0; i < active; i++)
        {
            GroundMesh field = fields[i].As<GroundMesh>();
            field.contact(rigs);
            field.outcrops.update(scenery, field.Position, field.material, field.gravel);
        }
        sand.dirty.Clear();
        if (guest)
        {
            session.prediction.restore(session.pair(this));
        }
        if (!session.playing)
        {
            replay.@record(this);
        }
    }

    public override void _Process(double dt)
    {
        if (!IsNodeReady())
        {
            return;
        }
        if (loading)
        {
            if (session.playing)
            {
                session.tick(this, dt);
                if (!session.playing)
                {
                    CancelEntry();
                    return;
                }
            }
            LoadFrame(dt);
            return;
        }
        if (outposts != null)
        {
            outposts.sync(sand);
        }
        if (mode == RideGame.Mode.GARAGE)
        {
            updates.poll(dt, mode == RideGame.Mode.GARAGE);
        }
        if (mode == RideGame.Mode.FRIEND || session.playing)
        {
            session.tick(this, dt);
            if (loading) return;
        }
        if (DistantTravel())
        {
            PrepareRide(null);
            return;
        }
        if (mode == RideGame.Mode.WALK && cameras.Count != 0)
        {
            bay.walk(cameras[0].As<ChaseCamera>(), menu_pad, Math.Min(dt, .06), riders[0].As<Machine>());
        }
        else if (mode == RideGame.Mode.REPLAY)
        {
            replay.update(this, Math.Min(dt, .06));
        }
        else if (mode == RideGame.Mode.RIDE)
        {
            prefs.present(this);
            update_scene(Math.Min(dt, .08));
        }
        else if (mode == Mode.FRIEND && (lookout >= 0 || lobby.preview()))
        {
            menu_time += dt;
            orbit_menu();
        }
        else if (new GArray { RideGame.Mode.GARAGE, RideGame.Mode.SHOP, RideGame.Mode.JOIN }.Contains(mode) || (mode == RideGame.Mode.HELP && from_mode == RideGame.Mode.GARAGE))
        {
            prefs.present(this);
            menu_time += dt;
            if (mode == RideGame.Mode.SHOP)
            {
                pit.preview(this, dt);
            }
            orbit_menu();
        }
        status_time = Math.Max(0, status_time - dt);
        ui.QueueRedraw();
    }

    // Bound the playable district around the selected drop. Leave the underlying
    // world coordinates alone so older trails, saved lines and events still fit.
}
