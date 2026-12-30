using Slipcrest.Rendering.Vehicles;
using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Camera;

/// <summary>One camera per rider, with its own slope, orbit and suspension filters.</summary>
public partial class ChaseCamera : Camera3D
{
    // These property names are also used by the Godot HUD and replay scenes.
    public bool initialized { get; set; }
    public int mode { get; set; }
    public int slot { get; set; }
    public double slot_aspect { get; set; } = 1.7778;
    public bool shake { get; set; } = true;
    public double breach { get; set; }
    public double heading { get; private set; }
    public double look { get; private set; }
    public bool rear { get; private set; }
    public double pull_view { get; private set; }
    private double _elevation, _previousSpeed, _surge, _travel, _lean, _sight, _eyeGrade, _boom = 1;
    private Vector3 _focus, _grade, _partnerOffset;

    // Filter in world space. A rear view immediately sees the opposite
    // incline, and orbiting does not need to reinitialize the slope filter.
    private double TravelAngle(VehicleDynamics body, SandSimulation sand, double dt, Vector3 facing, Vector3 planar)
    {
        double speed = planar.Length();
        var path = planar.Normalized();
        double rise = body.Velocity.Y / Max(5, speed);
        var target = path * (float)rise * (float)Smooth(1, 5, speed);
        double weight = body.Grounded ? 1 : 0;
        var at = body.Position + planar * .075f;
        if (!body.Grounded && body.Velocity.Y < 0)
        {
            const double lead = .18;
            at = body.Position + body.Velocity * (float)lead;
            at.Y = (float)(at.Y - .5 * 9.81 * lead * lead);
            weight = 1 - Smooth(-1.2, 1.2, at.Y - body.Com - sand.Base(at.X, at.Z, at.Y));
        }
        if (weight > 0)
        {
            var n = sand.Support(at.X, at.Z, at.Y);
            var plane = new Vector3(-n.X, 0, -n.Z) / Max(.5f, n.Y);
            if (body.Grounded)
                plane += path * (float)(rise - plane.Dot(path)) * .66f * (float)Smooth(3, 13, speed);
            target = target.Lerp(plane, (float)weight);
        }
        target = target.LimitLength(.82f);
        _grade = initialized ? _grade.MoveToward(_grade.Lerp(target, (float)(1 - Exp(-dt * 8))), (float)(dt * 1.14)) : target;
        double tilt = Atan(_grade.Dot(facing));
        return tilt < 0 ? Max(-.25, tilt * .55) : tilt;
    }

    private double Yaw(VehicleDynamics body, Vector3 planar)
    {
        var nose = body.Orientation.Z;
        double yaw = Atan2(nose.X, nose.Z);
        // The projected nose reverses during a flip. Follow travel until
        // the chassis is upright, keeping a stable heading on vertical hops.
        if (!body.Grounded || Abs(nose.Y) > .86 || body.Orientation.Y.Y < .25)
        {
            if (planar.LengthSquared() > 4) return Atan2(planar.X, planar.Z);
            return initialized ? heading : yaw;
        }
        double slide = Max(body.SlideControl, body.PowerOversteer);
        return slide > 0 && mode != 2 ? Mathf.LerpAngle(yaw, Atan2(planar.X, planar.Z), .58 * slide) : yaw;
    }

    private void FrameTow(VehicleDynamics body, VehicleDynamics? partner, double dt, Vector2 orbit, double speed, bool back)
    {
        double pair = 0;
        if (partner != null && body.Disabled <= 0 && !back && mode == 0)
        {
            var separation = partner.Position - body.Position;
            pair = (1 - Smooth(3, 11, speed)) * (1 - Smooth(8, 13, separation.Length())) * (1 - Smooth(.02, .25, orbit.Length()));
            if (pair > 0) _partnerOffset = separation;
        }
        pull_view = initialized ? Mix(pull_view, pair, 1 - Exp(-dt * 6)) : pair;
    }

    public void Follow(VehicleDynamics body, SandSimulation sand, double dt, Vector2 orbit,
        bool back, Tumble? fall, VehicleDynamics? partner)
    {
        var v = body.Velocity;
        var planar = new Vector3(v.X, 0, v.Z);
        double speed = v.Length(), forward = planar.Dot(body.Orientation.Z);
        bool down = body.Disabled > 0;
        if (initialized && shake && dt > 0 && body.Grounded && !down)
            _surge = Mix(_surge, Clamp((forward - _previousSpeed) / (dt * 12), -1, 1), 1 - Exp(-dt * 5));
        else _surge = initialized && shake ? Mathf.MoveToward(_surge, 0, dt * 4) : 0;
        _previousSpeed = forward;
        double yaw = Yaw(body, planar);
        FrameTow(body, partner, dt, orbit, speed, back);
        double falling = 0;
        if (down)
        {
            falling = Smooth(0, .61, VehicleDynamics.LieTime - body.Disabled);
            if (fall != null)
            {
                yaw = fall.Heading - fall.Flank * .76 * falling;
                orbit.X = (float)(orbit.X * (1 - falling));
            }
            else yaw = heading;
            back = false;
        }
        if (!initialized)
        {
            heading = yaw;
            look = _elevation = 0;
        }
        heading = Mathf.LerpAngle(heading, yaw, 1 - Exp(-dt * (body.Grounded ? 8.6 : 5.3)));
        look = Mix(look, -orbit.X * 2.71, 1 - Exp(-dt * 8));
        _elevation = Mix(_elevation, orbit.Y * 1.6, 1 - Exp(-dt * 7));
        rear = back;
        var facing = new Basis(Vector3.Up, (float)(heading + look + (rear ? PI : 0))).Z;
        bool helmet = mode == 2 && !rear && !down;
        CullMask = 1u | (2u << slot) | (8u << (1 - slot)) | (helmet ? 0u : 8u << slot);
        Near = helmet ? .064f : .119f;
        Far = 7000;
        KeepAspect = KeepAspectEnum.Height;

        var desired = body.Position;
        if (fall != null) desired = desired.Lerp(fall.Center(), (float)Smooth(0, .19, fall.Age));
        if (initialized && !down)
            _focus.Y = (float)(_focus.Y + v.Y * dt * Smooth(1, 5, Abs(v.Y)));
        _focus = _focus.Lerp(desired, initialized ? (float)(1 - Exp(-dt * 15)) : 1);
        _focus.X = desired.X;
        _focus.Z = desired.Z;
        double tilt = TravelAngle(body, sand, dt, facing, planar) * (1 - falling);
        if (!helmet || !initialized)
        {
            _sight = 0;
            _eyeGrade = tilt;
        }
        if (helmet) Cockpit(body, planar, dt, speed, yaw, tilt, facing);
        else Chase(body, sand, dt, Smooth(0, 42, speed), tilt, facing, orbit, falling);
        initialized = true;
    }

    private void Cockpit(VehicleDynamics body, Vector3 planar, double dt, double speed, double yaw, double tilt, Vector3 facing)
    {
        var eye = body.Kind switch
        {
            4 => new Vector3(.342f, .857f, .011f),
            5 => new Vector3(.38f, .849f, .102f),
            _ => body.Caged ? new Vector3(0, .735f, .012f) : new Vector3(0, .952f, -.062f)
        };
        double load = Clamp(body.Velocity.Y * .002 - body.Impact * .049 - body.SurfacePulse * .017, -.06, .042);
        _travel = initialized && shake ? Mix(_travel, load, 1 - Exp(-dt * 11)) : 0;
        _lean = initialized && shake ? Mix(_lean, Clamp(-body.Spin.Y * .071, -.072, .072), 1 - Exp(-dt * 7)) : 0;
        Position = body.Position + body.Orientation * (eye + new Vector3((float)_lean, (float)_travel, (float)(-.043 * _surge)));

        // A short look toward the slide exit yields to right-stick input.
        double lead = Clamp(Mathf.Wrap(yaw - heading, -PI, PI), -.20, .20);
        if (planar.LengthSquared() > 16 && body.Grounded)
            lead += Clamp(Mathf.Wrap(Atan2(planar.X, planar.Z) - heading, -PI, PI), -.94, .94) * .31;
        _sight = shake ? Mix(_sight, lead * (1 - Smooth(.04, .42, Abs(look))), 1 - Exp(-dt * 9)) : 0;
        _eyeGrade = Mix(_eyeGrade, tilt, 1 - Exp(-dt * 11));
        facing = facing.Rotated(Vector3.Up, (float)_sight);
        double nose = !body.Grounded && speed > 5 ? 0 : Mix(body.Orientation.Z.Y, Sin(_eyeGrade), .53);
        var ahead = facing + Vector3.Up * (float)Clamp(nose * .92 - (body.Caged ? .224 : .309) - _elevation * .23, -.94, .54);
        LookAt(Position + ahead, Vector3.Up);
        RotateZ((float)(_lean * .55));
        Fov = slot_aspect < 2 ? 88 : 72;
    }

    private void Chase(VehicleDynamics body, SandSimulation sand, double dt, double speed, double tilt, Vector3 facing,
        Vector2 orbit, double falling)
    {
        bool wide = mode == 1;
        double back = (wide ? 6.12 : 4.02) + .66 * speed + .28 * _surge;
        double height = (wide ? 2.13 : 1.48) + .36 * speed + _elevation;
        if (body.Caged)
        {
            back += body.Kind == 5 ? 2.22 : 1.38;
            height += body.Kind == 5 ? .58 : .39;
        }
        double frame = !rear && shake ? breach * (1 - Smooth(.02, .27, orbit.Length())) : 0;
        back += 3.4 * frame + 1.63 * falling;
        height += .78 * falling;
        if (slot_aspect > 2.4) back *= 1.28;

        var along = facing * (float)Cos(tilt) + Vector3.Up * (float)Sin(tilt);
        var up = Vector3.Up * (float)Cos(tilt) - facing * (float)Sin(tilt);
        double climb = Smooth(0, .25, tilt);
        var pos = _focus - along * (float)back + up * (float)(height - .18 * climb);
        var target = _focus + up * (float)(.44 + .11 * climb) + along * 1.15f;
        target += up * (float)((height + 1.26) * frame);
        target = target.Lerp(_focus + Vector3.Up * .15f, (float)falling);
        if (pull_view > .001 && !rear && !wide)
        {
            var mid = _focus + _partnerOffset * .45f + Vector3.Up * .15f;
            float angle = _partnerOffset.Dot(body.Orientation.Z) < 0 ? 1.07f : -.65f;
            var ray = new Basis(Vector3.Up, angle) * facing;
            double arm = (3.25 + _partnerOffset.Length() * .54) * Clamp(1.34 / slot_aspect, 1, 1.4);
            pos = pos.Lerp(mid - ray * (float)arm + Vector3.Up * 2.15f, (float)pull_view);
            target = target.Lerp(mid, (float)pull_view);
        }
        // In a tunnel the boom shortens at once before a wall and grows back slowly.
        double free = sand.Field is { } field && World.Groundwork.Passage(target.X, target.Z) is { } passage
            ? passage.Sight(target, pos, .3f, field.Base(target.X, target.Z)) : 1;
        _boom = initialized && shake ? Min(free, _boom + dt * 1.2) : free;
        pos = target.Lerp(pos, (float)_boom);
        // Sweep the boom above the actual displaced surface.
        for (int i = 1; i <= 9; ++i)
        {
            double t = i / 9.0;
            var probe = target.Lerp(pos, (float)t);
            pos.Y = (float)(pos.Y + Max(0, (sand.Height(probe.X, probe.Z, target.Y) + .41 - probe.Y) / t));
        }
        // A wave lifts it as it passes, or it would look out from inside the water.
        if (!sand.Under(pos.X, pos.Z, pos.Y)) pos.Y = (float)Max(pos.Y, sand.WaterLevel(pos.X, pos.Z) + .45);
        if (shake) pos.Y = (float)(pos.Y + .073 * Sin(body.RideTime * 41) * body.Impact);
        Position = pos;
        LookAt(target, Vector3.Up);
        double fov = slot_aspect < 2.4 ? (57 + speed * 8) * Clamp(1.5 / slot_aspect, 1, 1.34) : 40 + speed * 4;
        fov += _surge * 1.6;
        Fov = (float)Mix(fov, Max(fov, slot_aspect < 2.4 ? 83 : 66), frame);
    }

    public void portrait(double subject)
    {
        if (subject <= 0)
        {
            Attributes = null;
            return;
        }
        if (Attributes is not CameraAttributesPractical lens) Attributes = lens = new();
        double close = 1 - Smooth(1.7, 3.9, subject);
        lens.DofBlurFarEnabled = lens.DofBlurNearEnabled = true;
        lens.DofBlurFarDistance = (float)(subject + Mix(1.14, .34, close));
        lens.DofBlurFarTransition = (float)Mix(19, 4.7, close);
        lens.DofBlurNearDistance = (float)Max(.12, subject * .64);
        lens.DofBlurNearTransition = (float)(.57 * subject);
        lens.DofBlurAmount = (float)(.056 + .116 * close);
    }
}
