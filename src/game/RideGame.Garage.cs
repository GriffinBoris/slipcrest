#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Camera;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    public void garage()
    {
        home.reset();
        prefs.open = false;
        clear();
        session.close(this);
        if (session is RoomRide)
        {
            session = new FriendRide();
        }
        if (training)
        {
            switch_world(free_world);
            free_world = null;
            rescue.Visible = false;
            training = false;
            layout = return_layout;
        }
        joining_rescue = false;
        mode = RideGame.Mode.GARAGE;
        cursor = 0;
        active = 1;
        controls.reconnect = -1;
        controls.slots = new GArray { RideControls.LEFT, RideControls.NONE };
        resize();
        showcase();
    }

    public void showcase()
    {
        clear();
        lookout = -1;
        Vector2 overlook = new Vector2(6340, -1496);
        if (mode == RideGame.Mode.SHOP)
        {
            bay.show_vehicle(sand, overlook);
            bay.award(trophies);
        }
        create_player(0, overlook, -.94, true);
        desert.conditions(mode == RideGame.Mode.SHOP ? 0 : weather, 0.0, riders);
        rigs[0].As<VehicleRig>().headlights(desert.lamp_needed);
        bool pair_preview = mode == RideGame.Mode.GARAGE && rows()[cursor].AsString() == "Tow rescue";
        if (pair_preview || (layout > 0 && mode != RideGame.Mode.SHOP))
        {
            Vector2 pair = riders[0].As<Machine>().caged() || new GArray { 2, 4, 5 }.Contains(selection[1].AsInt32()) || pair_preview ? new Vector2(-2.9f, 2.10f) : new Vector2(-2.16f, 1.65f);
            if ((selection.Contains(5) && !pair_preview) || (pair_preview && rescue_length == 2))
            {
                pair *= 1.32f;
            }
            create_player(1, overlook + pair, -.70, true);
        }
        if (views.Count == 0)
        {
            return;
        }
        fields[0].As<GroundMesh>().sync(riders[0].As<Machine>().p);
        fields[0].As<GroundMesh>().contact(rigs);
        cameras[0].As<ChaseCamera>().CullMask = (uint)(1 | 2 | 8 | 16);
        orbit_menu();
    }

    public string place_name(int zone) => PlaceName(zone);

    internal static string PlaceName(int zone)
    {
        if (zone >= CoastDrops.First) return CoastDrops.Names[zone - CoastDrops.First];
        if (zone >= PARK_START)
        {
            return Parks.PLACES[zone - PARK_START].AsString();
        }
        if (zone == MARKED)
        {
            return "Marked line";
        }
        return zone == Drops.WILD ? "Wild Dunes" : Machine.PLACES[zone].AsString();
    }

    public Vector2 start_at(int zone)
    {
        if (zone >= CoastDrops.First) return CoastDrops.Sites[zone - CoastDrops.First];
        if (zone >= PARK_START)
        {
            return Parks.SITES[zone - PARK_START].AsVector2();
        }
        if (zone == MARKED)
        {
            return saved_marks[0].AsGodotArray()[0].AsVector2();
        }
        return zone == Drops.WILD ? wild : Machine.SITES[zone].AsVector2();
    }

    public int overview()
    {
        if (mode == Mode.FRIEND && lobby.preview()) return lobby.zone;
        if (mode != RideGame.Mode.GARAGE)
        {
            return -1;
        }
        GArray labels = rows();
        if (cursor >= labels.Count)
        {
            return -1;
        }
        if (new GArray { "Activity", "Drop zone" }.Contains(labels[cursor]))
        {
            if (activity == RideEvents.HERON) return PARK_START + Parks.WASH;
            if (activity == RideEvents.DRAG)
            {
                return PARK_START + 5;
            }
            if (activity == RideEvents.CLIMB)
            {
                return PARK_START;
            }
            if (activity == RideEvents.SPRINT)
            {
                return 0;
            }
            if (activity == RideEvents.CUSTOM || labels[cursor].AsString() == "Activity")
            {
                return -1;
            }
            return site;
        }
        if (labels[cursor].AsString() == "Dune seed")
        {
            return Drops.WILD;
        }
        return -1;
    }

    // A long two-vehicle orbit can put the camera behind the ridge. Clear
    // the near plane and the intervening crest without moving either vehicle.
    public Vector3 garage_eye(Vector3 at, Vector3 ray, double radius)
    {
        double rise = .68 + .22 * Math.Sin(menu_time * .22);
        for (int i = 2; i < 9; i++)
        {
            double t = i * .125;
            Vector3 point = at + ray * (float)(radius * t);
            double surface = sand.height(point.X, point.Z);
            rise = Math.Max(rise, (surface - at.Y + .12) / t + .58);
        }
        return at + ray * (float)radius + Vector3.Up * (float)rise;
    }

    public void orbit_menu()
    {
        if (cameras.Count == 0)
        {
            return;
        }
        ChaseCamera cam = cameras[0].As<ChaseCamera>();
        if (mode == RideGame.Mode.SHOP)
        {
            bay.orbit(cam, menu_time, riders[0].As<Machine>(), pit.lab || pit.log_open);
            return;
        }
        int zone = overview();
        bool changed = zone != lookout;
        if (changed)
        {
            lookout = zone;
            foreach (Variant rigValue in rigs)
            {
                VehicleRig rig = rigValue.As<VehicleRig>();
                rig.Visible = zone < 0;
            }
            if (zone < 0)
            {
                fields[0].As<GroundMesh>().sync(riders[0].As<Machine>().p);
            }
        }
        if (zone >= 0)
        {
            Vector2 xz = start_at(zone);
            Vector3 ground = new Vector3(xz.X, (float)sand.@base(xz.X, xz.Y), xz.Y);
            if (changed)
            {
                fields[0].As<GroundMesh>().sync(ground);
            }
            fields[0].As<GroundMesh>().wind_at(sand.airflow(menu_time));
            Vector3 menuRay = new Vector3((float)(.22 * Math.Sin(menu_time * .155)), 0.0f, 1.0f).Normalized();
            menuRay = menuRay.Rotated(Vector3.Up, CoastDrops.Heading(zone));
            Vector3 look = ground + menuRay * 96.0f;
            cam.Far = 5400.0f;
            cam.Fov = 51.0f;
            cam.Position = ground + Vector3.Up * 14.0f - menuRay * 9.0f;
            look.Y = (float)(Mathf.Lerp(ground.Y, sand.@base(look.X, look.Z), .53) - 4.0);
            cam.LookAt(look, Vector3.Up);
            if (xz.Y < -1440) fields[0].As<GroundMesh>().TimeSurf(menu_time);
            _ocean.Display(menu_time, xz.Y < -750);
            return;
        }
        _ocean.Display(menu_time, false);
        fields[0].As<GroundMesh>().wind_at(sand.airflow(menu_time));
        Vector3 at = riders[0].As<Machine>().p + Vector3.Up * .26f;
        bool solo = riders.Count == 1;
        bool rail = riders[0].As<Machine>().caged() || (!solo && riders[1].As<Machine>().caged());
        double orbit = mode != RideGame.Mode.SHOP ? .21 * Math.Sin(menu_time * .18) : .72 * Math.Sin(menu_time * .28);
        Vector3 ray = new Basis(Vector3.Up, (float)(1.31 + orbit)).Z;
        double radius = solo ? (rail ? 6.7 : 4.98) : (rail ? 9.6 : 7.53);
        if (riders[0].As<Machine>().kind == 5 || (!solo && riders[1].As<Machine>().kind == 5))
        {
            radius *= 1.29;
        }
        Vector3 eye = garage_eye(at, ray, radius);
        Vector3 target = at + Vector3.Up * .01f;
        cam.Position = eye;
        cam.Fov = (float)(solo ? 32.0 : 36.0);
        cam.LookAt(target, Vector3.Up);
        cam.RotateY((float)(solo ? .194 : .302));
        cam.Far = 5400.0f;
    }
}
