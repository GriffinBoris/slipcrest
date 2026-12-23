#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Camera;
using Slipcrest.Delivery;
using System.Runtime.InteropServices;

namespace Slipcrest.Runtime;

public partial class DispatchTour : RefCounted
{
    // The preview is five real rides cut together in the same live world. Keep
    // cameras on the same absolute path for the original / new comparison.
    public const double STEP = 1.0 / 120.0;
    public const int LENGTH = 2400;
    public int ticks = 0;
    public RideGame g;
    public DeliveryRoute job;
    public Works scene;
    private readonly List<float> states = new(LENGTH * 7);
    public double min_eye = double.PositiveInfinity;
    public double grip = 0.0;
    public int stops = 0;
    public double air = 0.0;
    public int crashes = 0;
    public double speed = 0.0;
    public static readonly GArray LOCATIONS = new GArray { "Copper Wells", "Service road", "Redwind Mill", "Iron Cut", "Six Pack" };

    public void setup(RideGame game) => setup(game, null);
    public void setup(RideGame game, DeliveryRoute run) => setup(game, run, null);
    public void setup(RideGame game, DeliveryRoute run, Works assets)
    {
        g = game;
        job = run;
        scene = assets;
        g.SetProcess(false);
        g.ui.Visible = false;
        g.hud = false;
        g.garage();
        g.site = 0;
        g.weather = OS.GetCmdlineUserArgs().Contains("--sunset") ? 1 : 0;
        g.selection = new GArray { 0, 1 };
        g.sand.reseed(0);
        g.launch();
        if (job != null)
        {
            CopperRun.attach(job, g);
            job.reset();
        }
        spawn(new Vector2(-214.0f, -262.0f), 0.0);
    }

    public void spawn(Vector2 p, double yaw)
    {
        g.clear_fall(0);
        g.riders[0].As<Machine>().spawn(p, yaw);
        g.cameras[0].As<ChaseCamera>().initialized = false;
        g.cameras[0].As<ChaseCamera>().portrait(0.0);
    }

    public void drive()
    {
        double gas = 0.0;
        if (ticks < 360)
        {
            gas = ticks > 101 ? .65 : 0.0;
        }
        else if (ticks < 648)
        {
            if (ticks == 360)
            {
                stops = 1;
                Vector2 road = new Vector2(-202.0f, -167.0f);
                if (job != null)
                {
                    job.truck_s = 91.0;
                    job.truck_speed = 8.0;
                }
                spawn(road, .964);
            }
            gas = .72;
        }
        else if (ticks < 1392)
        {
            if (ticks == 648)
            {
                stops = 2;
                spawn(new Vector2(16.0f, 40.0f), .068);
            }
        }
        else if (ticks < 1728)
        {
            if (ticks == 1392)
            {
                stops = 3;
                spawn(new Vector2(338.0f, 337.0f), 0.0);
            }
            gas = .72;
        }
        else
        {
            if (ticks == 1728)
            {
                stops = 4;
                spawn(new Vector2(-484.0f, 390.0f), 0.0);
            }
            gas = 1.0;
        }
        g.advance(STEP, new GArray { new GArray { gas, 0.0, 0.0, 0.0, 0.0, false } });
        if (job != null)
        {
            CopperRun.tick(job, g, STEP);
        }
        Machine m = g.riders[0].As<Machine>();
        air = Math.Max(air, m.best_air);
        crashes = Math.Max(crashes, m.crash_count);
        speed = Math.Max(speed, m.speed());
        ticks += 1;
    }

    public Vector3 pos(double x, double y, double z)
    {
        return new Vector3((float)x, (float)(g.sand.@base(x, z) + y), (float)z);
    }

    public void shot(Vector3 eye, Vector3 point, double fov) => shot(eye, point, fov, false);
    public void shot(Vector3 eye, Vector3 point, double fov, bool portrait)
    {
        ChaseCamera c = g.cameras[0].As<ChaseCamera>();
        c.GlobalPosition = eye;
        c.LookAt(point, Vector3.Up);
        c.Fov = (float)fov;
        c.portrait(portrait ? eye.DistanceTo(point) : 0.0);
        min_eye = Math.Min(min_eye, eye.Y - g.sand.height(eye.X, eye.Z));
        states.Add(eye.X);
        states.Add(eye.Y);
        states.Add(eye.Z);
        states.Add(point.X);
        states.Add(point.Y);
        states.Add(point.Z);
        states.Add((float)fov);
    }

    public void present(double dt)
    {
        g.update_scene(dt);
        if (scene != null)
        {
            scene.render_live(g, dt);
        }
        double t = ticks * STEP;
        double s = 0.0;
        if (t <= 3.0)
        {
            s = t / 3.0;
            shot(pos(-210.2 - 2.0 * s, 1.82 + 1.1 * s, -269.0 + 8.0 * s * s), pos(-214.0, 1.78, -260.0 + 10.0 * s * s), 38.0);
        }
        else if (t <= 5.4)
        {
            s = (t - 3.0) / 2.4;
            shot(pos(-204.0 + s * 19.0, 5.46 - 2.3 * s, -179.0 + s * 8.0), pos(-196.0 + s * 18.0, 1.4, -160.0 + s * 11.0), 39.0);
        }
        else if (t <= 9.1)
        {
            s = (t - 5.4) / 3.7;
            shot(pos(16.5 - s * 6.0, 2.07 + 1.21 * s, 24.0 + s * 4.0), pos(20.0, 4.56, 44.0), 45.0);
        }
        else if (t <= 11.6)
        {
            s = (t - 9.1) / 2.5;
            shot(pos(21.2 + s * 2.0, 2.44, 38.4 - .61 * s), new Vector3(24.54f, 20.61f, 41.88f), 33.0, true);
        }
        else if (t <= 14.4)
        {
            s = (t - 11.6) / 2.8;
            shot(pos(333.4 + s * 6.0, 2.7 + 4.3 * s, 325.0 + 12.0 * s), pos(337.1, 5.63, 364.0), 38.0);
        }
        else
        {
            s = t - 14.4;
            Vector3 rider = g.riders[0].As<Machine>().p;
            Vector3 offset = new Vector3((float)(-6.3 + 1.15 * Math.Cos(s)), (float)(1.24 + .55 * Math.Cos(s * 1.12)), (float)(-3.8 + 1.11 * s));
            Vector3 eye = rider + offset;
            eye.Y = (float)Math.Max(eye.Y, g.sand.@base(eye.X, eye.Z) + .75);
            shot(eye, rider + new Vector3(0.0f, .16f, .29f), 34.0);
        }
        grip = Math.Max(grip, g.rigs[0].As<VehicleRig>().grip_error);
    }

    public bool check()
    {
        HashingContext h = new HashingContext();
        h.Start(HashingContext.HashType.Sha256);
        h.Update(MemoryMarshal.AsBytes(CollectionsMarshal.AsSpan(states)).ToArray());
        bool ok = stops == 4 && speed > 45.0 && min_eye > .22 && grip < .005 && (job == null || job.water > .99);
        GD.Print("TOUR ", ok ? "PASS" : "FAIL", " speed ", speed, " min clearance ", min_eye, " grip ", grip, " flight ", air, " crashes ", crashes, " views ", states.Count / 7, " cameras ", Convert.ToHexStringLower(h.Finish()));
        return ok;
    }
}
