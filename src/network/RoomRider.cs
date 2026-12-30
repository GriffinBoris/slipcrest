#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Camera;
using Slipcrest.Rendering.Effects;
using Slipcrest.Rendering.Vehicles;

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

    private Tumble _fall;

    internal void StepFall(double dt)
    {
        if (rig == null || model.caged()) return;
        if (model.disabled <= 0)
        {
            if (_fall == null) return;
            _fall = null;
            rig.stance.Reattach();
            detail_delay = 0;
            return;
        }
        if (!rig.Visible) return;
        if (_fall == null)
        {
            rig.sync();
            var body = model.physics;
            body.CrashVelocity = model.v;
            body.CrashSpin = model.spin;
            body.CrashYaw = Math.Atan2(model.basis.Z.X, model.basis.Z.Z);
            _fall = new Tumble();
            _fall.Launch(rig.stance, body, model.sand.soil);
        }
        // Only the fallen rider's machine sends terrain strokes.
        _fall.Advance(dt, false);
        if (spray != null && _fall.DustVelocity.LengthSquared() > 1)
            spray.RiderContact(_fall.DustAt, _fall.DustVelocity, dt);
    }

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

    public void present(RideGame g, double dt, double distance, bool audible, int rank)
    {
        if (rig == null)
        {
            rig = new VehicleRig();
            g.desert.AddChild(rig);
            rig.setup(model, true);
            rig.paint(build[7]);
            rig.rims(build[8]);
            rig.headlights(g.desert.lamps_at(model.p));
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
            _fall?.Pose(rig.stance);
            model.physics.Weather(model.sand.soil, dt);
            rig.wear(model.physics);
            rig.headlights(g.desert.lamps_at(model.p));
        }
        long age = (long)Time.GetTicksMsec() - seen;
        if (distance < 130.0)
        {
            if (spray == null)
            {
                spray = new WheelSpray();
                g.desert.AddChild(spray);
            }
            spray.DistanceBudget(distance, rank, g.prefs.light_spray);
            spray.Sync(model.physics, model.sand.soil, model.sand.revision, dt, age <= 220);
        }
        else if (spray != null)
        {
            spray.Free();
            spray = null;
        }
        audible = audible && g.audio_on && age <= 400;
        if (motor != null && !audible)
        {
            motor.stop();
            motor.QueueFree();
            motor = null;
        }
        if (audible && motor == null)
        {
            motor = new EngineSound();
            g.AddChild(motor);
            motor.exhaust = build[9];
            motor.setup(model.kind, -1);
        }
        if (motor != null)
        {
            motor.spatial(((RoomRide)g.session).focus(g), model, g.cameras[0].As<ChaseCamera>().Basis.X, dt);
            motor.mix_engine(model, dt, true, .48 / (1.0 + distance * .09));
        }
    }
}
