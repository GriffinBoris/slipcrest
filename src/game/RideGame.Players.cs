#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;
using Slipcrest.Camera;
using Slipcrest.Rendering.Effects;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Rendering.Vehicles;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    public void switch_world(Sand world)
    {
        sand = world;
        foreach (Variant fieldValue in fields)
        {
            GroundMesh field = fieldValue.As<GroundMesh>();
            field.model = sand;
            field.revision = -1;
        }
    }

    // Online play can use the second camera slot with a single visible view.
    // Terrain buffers, on the other hand, belong only to active local views.
    public void sync_terrain_views() => SyncTerrainViews(null);

    private void SyncTerrainViews(TrackAtlas prepared)
    {
        while (fields.Count > active)
        {
            GroundMesh terrain = PopAt(fields, fields.Count - 1).As<GroundMesh>();
            desert.receivers.Remove(terrain);
            terrain.Free();
        }
        while (fields.Count < active)
        {
            GroundMesh terrain = new GroundMesh();
            desert.AddChild(terrain);
            terrain.setup(sand, 2 << fields.Count, fields.Count != 0 ? fields[0].As<GroundMesh>().tracks : prepared);
            fields.Add(terrain);
            if (desert.climate >= 0)
            {
                terrain.atmosphere(desert.climate);
                desert.receivers.Add(terrain);
            }
        }
    }

    public void resize()
    {
        if (!(panels.Count == 0))
        {
            sync_terrain_views();
        }
        prefs.apply_scale(this);
        Vector2 full = GetViewport().GetVisibleRect().Size;
        if (mode == RideGame.Mode.REPLAY && replay.live && !(views.Count == 0))
        {
            panels[0].As<TextureRect>().Size = full;
            views[0].As<SubViewport>().Size = GetWindow().Size;
            return;
        }
        Vector2 sz = full;
        if (active == 2)
        {
            if (layout == 1)
            {
                sz.X = (float)Math.Floor((double)(sz.X * .5));
            }
            else
            {
                sz.Y = (float)Math.Floor((double)(sz.Y * .5));
            }
        }
        for (int i = 0; i < views.Count; i++)
        {
            bool visible = i < active;
            views[i].As<SubViewport>().RenderTargetUpdateMode = visible ? SubViewport.UpdateMode.Always : SubViewport.UpdateMode.Disabled;
            panels[i].As<TextureRect>().Visible = visible;
            if (!visible)
            {
                views[i].As<SubViewport>().Size = new Vector2I(2, 2);
                continue;
            }
            // Match the actual panel pixels. Scaling twice made a 1080p Performance
            // ride fall as low as 805 x 453 even though telemetry said 68%.
            Vector2 pixels = (Vector2)GetWindow().Size * sz / full;
            views[i].As<SubViewport>().Size = (Vector2I)pixels.Ceil();
            panels[i].As<TextureRect>().Position = layout == 1 ? new Vector2(sz.X * i, 0) : new Vector2(0, sz.Y * i);
            panels[i].As<TextureRect>().Size = sz;
            cameras[i].As<ChaseCamera>().slot_aspect = sz.Aspect();
        }
    }

    public void clear()
    {
        if (trails is { Pending: true }) save_tracks();
        prefs.open = false;
        rear_view.reset();
        atlas.clear();
        foreach (Workshop.Journal journal in pit.Journals) journal.Sliding = 0.0;
        hud_owner = RideControls.NONE;
        hunt.clear();
        landscape = new DesertMap();
        if (life != null)
        {
            life.clear();
        }
        replay.reset();
        _wakes?.Reset();
        @event.stop();
        bay.Visible = false;
        tow.release();
        webbing.Visible = false;
        if (slough != null)
        {
            slough.clear();
        }
        stop_rumble();
        foreach (Variant engineValue in motors)
        {
            EngineSound engine = engineValue.As<EngineSound>();
            engine.stop();
        }
        foreach (GArray list in new GArray[] { motors, rigs, plumes })
        {
            foreach (Variant itemValue in list)
            {
                Node item = itemValue.As<Node>();
                item.Free();
            }
            list.Clear();
        }
        Array.Clear(_tumbles);
        falls = new GArray { default(Variant), default(Variant) };
        riders.Clear();
        markers.Clear();
        Array.Clear(Look);
    }

    public void create_player(int i, Vector2 where, double yaw) => create_player(i, where, yaw, false);
    public void create_player(int i, Vector2 where, double yaw, bool preview) => create_player(i, where, yaw, preview, Array.Empty<byte>());
    public void create_player(int i, Vector2 where, double yaw, bool preview, byte[] guest) => create_player(i, where, yaw, preview, guest, double.PositiveInfinity);
    public void create_player(int i, Vector2 where, double yaw, bool preview, byte[] guest, double height)
    {
        int slot = mode == RideGame.Mode.SHOP ? mechanic : i;
        int model = guest.Length == 0 ? selection[slot].AsInt32() : guest[0];
        bool preview_pair = preview && mode == RideGame.Mode.GARAGE && rows()[cursor].AsString() == "Tow rescue";
        if (training || preview_pair)
        {
            int lead = training ? rescue.driver : 0;
            model = slot == lead ? new GArray { Machine.RAIL, Machine.UTV, Machine.TRUCK }[rescue_length].AsInt32() : Machine.UTILITY;
        }
        GArray parts = guest.Length == 0 ? builds[slot].AsGodotArray()[model].AsGodotArray() : ToValues(guest[1..6]);
        Machine m = new Machine(sand, model, training || preview_pair ? new GArray() : parts);
        if (guest.Length == 0 && !training && !preview_pair && (!session.playing || session is RoomRide))
        {
            m.equip(pit.settings(this, slot, model));
        }
        m.air_assist = air_assist;
        m.classic = classic && !session.playing;
        m.spawn(where, yaw, height);
        GArray trim = training || preview_pair ? new GArray { 0, 0, 0, 0 } : trims[slot].AsGodotArray()[model].AsGodotArray();
        if (!(guest.Length == 0))
        {
            trim = ToValues(guest[6..]);
        }
        m.manual = trim[0].AsInt32() != 0;
        if (mode == RideGame.Mode.SHOP)
        {
            // The workshop floor is level. Physics resumes on the real dunes at launch.
            m.basis = Basis.Identity;
            m.p = bay.Position + Vector3.Up * (float)m.com;
        }
        riders.Add(m);
        VehicleRig rig = new VehicleRig();
        desert.AddChild(rig);
        rig.showroom = mode == RideGame.Mode.SHOP;
        rig.setup(m, slot == 1);
        rig.paint(trim[1].AsInt32());
        rig.graphics(m.livery);
        rig.rims(trim[2].AsInt32());
        rig.headlights(weather > 0 && mode != RideGame.Mode.SHOP && (weather != DesertSky.CYCLE || desert.lamp_needed));
        rig.sync();
        foreach (string key in new string[] { "Helmet", "Jacket", "SleeveL", "SleeveR" })
        {
            rig.joints[key].As<MeshInstance3D>().Layers = (uint)(8 << i);
        }
        rigs.Add(rig);
        if (preview || views.Count == 0)
        {
            return;
        }
        if (!m.caged()) _tumbles[i] = new Tumble();
        WheelSpray plume = new WheelSpray();
        desert.AddChild(plume);
        plumes.Add(plume);
        EngineSound engine = new EngineSound();
        AddChild(engine);
        engine.exhaust = trim[3].AsInt32();
        motors.Add(engine);
        cameras[i].As<ChaseCamera>().initialized = false;
        cameras[i].As<ChaseCamera>().mode = 0;
        cameras[i].As<ChaseCamera>().shake = shake;
    }

    // Build one replacement in the existing world. The remote guest owns a rig
    // and audio at index 1, but never occupies a local input or simulation slot.
    public Machine replace_player(int i, Machine old) => replace_player(i, old, Array.Empty<byte>());
    public Machine replace_player(int i, Machine old, byte[] guest)
    {
        Vector2 where = new Vector2(old.p.X, old.p.Z);
        double yaw = Math.Atan2(old.basis.Z.X, old.basis.Z.Z);
        int camera_mode = cameras.Count != 0 ? cameras[i].As<ChaseCamera>().mode : 0;
        clear_fall(i);
        create_player(i, where, yaw, false, guest, old.p.Y);
        Machine replacement = PopAt(riders, riders.Count - 1).As<Machine>();
        if (motors.Count != 0)
        {
            motors[i].As<EngineSound>().stop();
            cameras[i].As<ChaseCamera>().mode = camera_mode;
        }
        foreach (GArray list in new GArray[] { motors, rigs, plumes })
        {
            if (list.Count != 0)
            {
                list[i].As<Node>().Free();
                list[i] = PopAt(list, list.Count - 1);
            }
        }
        return replacement;
    }

    public void swap_vehicle(int i)
    {
        if (swap_choices[i].AsInt32() == selection[i].AsInt32())
        {
            resume();
            return;
        }
        if (session is RoomRide)
        {
            ((RoomRide)session).unhook(this);
            ((RoomRide)session).discontinuity(this);
        }
        hunt.reset(i);
        atlas.CancelTrail(i);
        selection[i] = swap_choices[i].AsInt32();
        tow.release();
        replay.reset();
        riders[i] = replace_player(i, riders[i].As<Machine>());
        Look[i] = default;
        if (session.playing)
        {
            session.link.mine = session.profile(this);
            if (!session.link.hosting)
            {
                session.prediction.reset_body();
                session.last_pose = 0;
            }
            session.next_send = 0;
        }
        save_stats();
        resume();
        notify_user(string.Format(CultureInfo.InvariantCulture, "Rider {0}    /    {1}", i + 1, RIDES[selection[i].AsInt32()].AsString()));
    }
}
