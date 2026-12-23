#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Camera;
using Slipcrest.Rendering.Effects;

namespace Slipcrest.Runtime;

public partial class RoomRider : RefCounted
{
    public Machine model;
    public byte[] build = [];
    public int epoch = -1;
    public int seen = 0;
    public GArray worm = new GArray();
    public int worm_seen = 0;
    public int changed = 0;
    public VehicleRig rig;
    public WheelSpray spray;
    public EngineSound motor;
    public int graphics = -1;
    public int number = 0;
    public double detail_delay = 0.0;
    public Vector3[] anchors = Array.Empty<Vector3>();
    public GArray setup_key = new GArray();
    public bool expedition = false;

    public void clear()
    {
        if (rig != null)
        {
            rig.Free();
            rig = null;
        }
        if (spray != null)
        {
            spray.Free();
            spray = null;
        }
        if (motor != null)
        {
            motor.stop();
            motor.QueueFree();
            motor = null;
        }
    }

    public void present(RideGame g, double dt, double distance, bool audible) => present(g, dt, distance, audible, 0);
    public void present(RideGame g, double dt, double distance, bool audible, int rank)
    {
        if (rig == null)
        {
            rig = new VehicleRig();
            g.desert.AddChild(rig);
            rig.setup(model, true);
            rig.paint(build[7]);
            if (expedition && ((RoomRide)g.session).rally.copper != null && ((RoomRide)g.session).rally.copper.works != null)
            {
                ((RoomRide)g.session).rally.copper.works.expedition(rig);
            }
            rig.rims(build[8]);
            rig.headlights(g.weather > 0 && (g.weather != 5 || g.desert.lamp_needed));
        }
        rig.Visible = distance < 1100.0;
        if (rig.Visible)
        {
            detail_delay -= dt;
            if (distance < 62.0 || detail_delay <= 0.0)
            {
                rig.sync(distance < 62.0 ? dt : 0.0);
                detail_delay = distance < 205.0 ? .055 : .19;
            }
            else
            {
                rig.Transform = new Transform3D(model.basis, model.p);
            }
            rig.dust(model.dust_load);
            if (g.weather == 5)
            {
                rig.headlights(g.desert.lamp_needed);
            }
        }
        if (distance < 130.0)
        {
            if (spray == null)
            {
                spray = new WheelSpray();
                g.desert.AddChild(spray);
            }
            spray.DistanceBudget(distance, rank, g.prefs.light_spray);
            spray.Sync(model.physics, model.sand.soil, model.sand.revision, dt, (long)Time.GetTicksMsec() - seen <= 220);
        }
        else if (spray != null)
        {
            spray.Free();
            spray = null;
        }
        if (motor != null && (!audible || !g.audio_on))
        {
            motor.stop();
            motor.QueueFree();
            motor = null;
        }
        if (audible && g.audio_on && motor == null)
        {
            motor = new EngineSound();
            g.AddChild(motor);
            motor.exhaust = build[9];
            motor.setup(model.kind, -1);
        }
        if (motor != null)
        {
            motor.spatial(((RoomRide)g.session).focus(g), model, g.cameras[0].As<ChaseCamera>().Basis.X, dt);
            motor.mix_engine(model, dt, audible && g.audio_on, .48 / (1.0 + distance * .09));
        }
    }
}
