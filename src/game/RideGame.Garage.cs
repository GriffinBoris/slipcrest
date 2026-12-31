#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Camera;
using Slipcrest.Rendering.Terrain;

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

    // A level shoulder in the dunes with the mountains behind it.
    private static readonly Vector2 Overlook = new(1263, 973);
    private Tween _previewFade;

    private PlantPreview Neighbours(int zone)
    {
        bool marked = mode != Mode.FRIEND && marked_available();
        int current = zone < 0 ? site : zone;
        Vector2 Next(int step) => start_at(Places.Next(current, step, marked));
        return new(zone < 0 ? start_at(site) : Next(-1), Next(1));
    }

    public void showcase()
    {
        clear();
        lookout = -1;
        if (mode == RideGame.Mode.SHOP)
        {
            bay.show_vehicle(sand, Overlook);
            bay.award(trophies);
        }
        create_player(0, Overlook, -.94, true);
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
            create_player(1, Overlook + pair, -.70, true);
        }
        if (views.Count == 0)
        {
            return;
        }
        var field = fields[0].As<GroundMesh>();
        if (Interactive) field.plants.Preview = Neighbours(-1);
        field.sync(riders[0].As<Machine>().p);
        field.contact(rigs);
        cameras[0].As<ChaseCamera>().CullMask = (uint)(1 | 2 | 8 | 16);
        orbit_menu();
    }

    public string place_name(int zone) => PlaceName(zone);

    internal static string PlaceName(int zone) => zone == MARKED ? "Marked line" : Places.Get(zone).Name;

    public Vector2 start_at(int zone) => zone == MARKED && marked_available()
        ? saved_marks[0].AsGodotArray()[0].AsVector2() : Places.Get(zone).At;

    private int CourseSite => activity switch
    {
        RideEvents.DRAG => Places.Field,
        RideEvents.SPRINT => Places.Blow,
        _ => site
    };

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
        string row = labels[cursor].AsString();
        if (row is not ("Activity" or "Drop zone") || activity == RideEvents.CUSTOM) return -1;
        return row == "Activity" && !RideEvents.FixedCourse(activity) ? -1 : CourseSite;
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

    // Keep the menu at full contrast as the distant plants fill in.
    private void FadePreview()
    {
        var panel = panels[0].As<TextureRect>();
        _previewFade?.Kill();
        panel.SelfModulate = new Color(.7f, .7f, .7f);
        _previewFade = panel.CreateTween();
        _previewFade.TweenProperty(panel, "self_modulate", Colors.White, .22);
    }

    public void orbit_menu() => OrbitMenu(overview());

    private void OrbitMenu(int zone)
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
        var field = fields[0].As<GroundMesh>();
        bool changed = zone != lookout;
        if (!changed && field.plants.Preview.HasValue)
            field.plants.sync(sand, new(field.Position.X, field.Position.Z), false);
        if (changed)
        {
            if (Interactive)
            {
                field.plants.Preview = Neighbours(zone);
                if (!loading) FadePreview();
            }
            lookout = zone;
            foreach (Variant rigValue in rigs)
            {
                VehicleRig rig = rigValue.As<VehicleRig>();
                rig.Visible = zone < 0;
            }
            if (zone < 0)
            {
                field.sync(riders[0].As<Machine>().p);
            }
        }
        if (zone >= 0)
        {
            Vector2 xz = start_at(zone);
            Vector3 ground = new Vector3(xz.X, (float)sand.@base(xz.X, xz.Y), xz.Y);
            if (changed)
            {
                field.sync(ground);
            }
            field.wind_at(sand.airflow(menu_time));
            DesertSky.breeze(menu_time, sand.airflow(menu_time).Z);
            Vector3 menuRay = new Vector3((float)(.22 * Math.Sin(menu_time * .155)), 0.0f, 1.0f).Normalized();
            menuRay = menuRay.Rotated(Vector3.Up, Places.Get(zone).Heading);
            Vector3 look = ground + menuRay * 96.0f;
            cam.Far = 5400.0f;
            cam.Fov = 51.0f;
            cam.Position = ground + Vector3.Up * 14.0f - menuRay * 9.0f;
            look.Y = (float)(Mathf.Lerp(ground.Y, sand.@base(look.X, look.Z), .53) - 4.0);
            cam.LookAt(look, Vector3.Up);
            field.TimeSurf(menu_time);
            _ocean.Display(menu_time);
            ShowLandmarks(menu_time);
            return;
        }
        _ocean.Hide();
        ShowLandmarks(menu_time);
        field.wind_at(sand.airflow(menu_time));
        DesertSky.breeze(menu_time, sand.airflow(menu_time).Z);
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
