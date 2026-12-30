#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Camera;
using Slipcrest.Input;
using Slipcrest.Rendering.Effects;
using Slipcrest.Rendering.Vehicles;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    public override void _PhysicsProcess(double dt)
    {
        if (demo) return;
        if (loading)
        {
            // Let the parked rider exchange timestamps under the entry cover.
            if (_steps == null && session.playing)
            {
                ++_syncTicks;
                if (session is RoomRide room) room.finish(this);
                else if (!session.link.hosting)
                    session.prediction.step(session.pair(this), RideState.REST, air_assist, false);
            }
            return;
        }
        if (mode != RideGame.Mode.RIDE || (session is RoomRide && ((RoomRide)session).watching != 0))
        {
            if (session.playing)
            {
                StepRide(dt, session.parked_input(riders[0].As<Machine>()));
            }
            return;
        }
        hold_hud(dt);
        var first = PollRider(0);
        var second = active == 2 ? PollRider(1) : null;
        long stamp = (long)Time.GetTicksUsec();
        StepRide(dt, first, second);
        prefs.physics_us = Mathf.Lerp(prefs.physics_us, (long)Time.GetTicksUsec() - stamp, .04);
    }

    private GArray PollRider(int slot)
    {
        var rider = riders[slot].As<Machine>();
        return prefs.control(controls.poll(slot, rider.manual, @event.kind == RideEvents.BUILD), rider);
    }

    // Scripted drives supply one array per rider. Live controls already have them.
    public void advance(double dt, GArray inputs) =>
        StepRide(dt, inputs[0].AsGodotArray(), active == 2 ? inputs[1].AsGodotArray() : null);

    private void ReadLook(int slot, GArray input)
    {
        if (input.Count >= 8) Look[slot] = (input[6].AsVector2(), input[7].AsBool());
    }

    internal void StepRide(double dt, GArray first, GArray second = null)
    {
        if (@event.countdown > 0.0)
        {
            @event.countdown = Math.Max(0.0, @event.countdown - dt);
            return;
        }
        bool group = session is RoomRide && session.playing;
        if (group)
        {
            ((RoomRide)session).step_peers(this, dt);
        }
        GArray pair = session.playing && !group ? session.pair(this) : riders;
        bool free = !training && @event.kind == RideEvents.FREE;
        if (free)
        {
            landscape.follow(sand, pair);
        }
        if (session.playing && !session.link.hosting)
        {
            session.controls = first;
            ReadLook(0, first);
            session.prediction.landscape = free ? landscape.obstacles : null;
            session.prediction.step(pair, first, air_assist, session.last_pose > 0);
            if (free) atlas.StepTrails(this, dt);
            _rumble(0, riders[0].As<Machine>(), session.last_impact, dt);
            session.last_impact = riders[0].As<Machine>().impact;
            _falls(pair, dt);
            _wash?.Capture(this);
            _ocean?.Capture(this);
            return;
        }
        if (tow.attached)
        {
            tow.step(atlas.stranded != null ? new GArray { riders[0].As<Machine>(), atlas.stranded } : (group ? session.pair(this) : pair), dt);
            if (!tow.attached && !string.IsNullOrEmpty(tow.reason))
            {
                if (session.playing && !group)
                {
                    session.announce(this, tow.reason);
                }
                else
                {
                    notify_user(tow.reason);
                }
            }
        }
        for (int i = 0; i < pair.Count; i++)
        {
            GArray a = i >= active ? session.partner_input() : i == 0 ? first : second;
            Machine m = pair[i].As<Machine>();
            if (i < active) ReadLook(i, a);
            m.clutch_pressed = a.Count >= 9 && a[8].AsBool() && m.manual;
            double previous_impact = m.impact;
            if (group && ((RoomRide)session).rally.held())
            {
                continue;
            }
            m.step(dt, a[0].AsDouble(), a[1].AsDouble(), a[2].AsDouble(), a[3].AsDouble(), a[4].AsDouble(), a[5].AsBool());
            if (m.p.Z < Simulation.Terrain.Coast.Blend && m.SeekShore(dt))
                ReturnToShore(i, m);
            if (free || m.p.Z is >= World.CoastalForest.Low and < World.CoastalForest.High)
            {
                landscape.contact(m);
            }
            if (free && (compact || group) && (group || !session.playing))
            {
                boundary(m);
            }
            if (i >= active)
            {
                continue;
            }
            _rumble(i, m, previous_impact, dt);
            if (!training)
            {
                mileage += m.v.Length() * dt;
                best_run = Math.Max(best_run, m.max_speed);
                best = Math.Max(best, m.best_air);
            }
        }
        if (!training)
        {
            pit.track(this, dt);
            if (free)
            {
                atlas.step(this, dt);
            }
        }
        if (pair.Count == 2)
        {
            pair[0].As<Machine>().collide(pair[1].As<Machine>());
        }
        hunt.step(this, dt);
        if (@event.tick(dt, riders, sand, event_profile))
        {
            save_stats();
        }
        if (training && rescue.Tick(dt, riders[0].As<Machine>().physics, riders[1].As<Machine>().physics, tow.attached, tow.tension))
        {
            @event.credits += 100 * (rescue_length + 1);
            rescue_count += 1;
            if (rescue_best == 0.0 || rescue.elapsed < rescue_best)
            {
                rescue_best = rescue.elapsed;
                rescue_times[rescue_length] = rescue_best;
            }
            save_stats();
        }
        _falls(pair, dt);
        if (group)
        {
            ((RoomRide)session).finish(this);
        }
        else if (session.playing)
        {
            ((RideSand)sand).finish(pair);
        }
        else
        {
            sand.settle(dt);
            sand.wind_near(riders);
        }
        _wash?.Capture(this);
        _ocean?.Capture(this);
    }

    public void _rumble(int i, Machine m, double previous_impact, double dt)
    {
        int slot = controls.slots[i].AsInt32();
        if (mode == RideGame.Mode.RIDE && !demo && slot >= 0)
        {
            Vector3 pulse = feedback[i].As<ControllerFeedback>().Pulse(m.physics, previous_impact, dt, vibration);
            if (pulse.Z > 0.0)
            {
                Godot.Input.StartJoyVibration(slot, pulse.X, pulse.Y, pulse.Z);
            }
        }
    }

    private readonly Tumble[] _tumbles = new Tumble[2];

    public void _falls(GArray pair, double dt)
    {
        for (int i = 0; i < pair.Count; i++)
        {
            Machine m = pair[i].As<Machine>();
            if (m.disabled <= 0.0)
            {
                clear_fall(i);
            }
            else if (!m.caged())
            {
                if (falls[i].As<Tumble>() == null)
                {
                    rigs[i].As<VehicleRig>().sync();
                    falls[i] = _tumbles[i] ??= new Tumble();
                    _tumbles[i].Launch(rigs[i].As<VehicleRig>().stance, m.physics, m.sand.soil);
                }
                var fall = falls[i].As<Tumble>();
                bool mark = sand.soil.Stream == null || (sand.soil.Stream.RoomForRider &&
                    (session is not RoomRide || fall.Center().DistanceSquaredTo(m.p) < 9 * 9));
                fall.Advance(dt, mark);
                if (i < plumes.Count && fall.DustVelocity.LengthSquared() > 1.0)
                {
                    plumes[i].As<WheelSpray>().RiderContact(fall.DustAt, fall.DustVelocity, dt);
                }
            }
        }
    }

    public void clear_fall(int i)
    {
        if (falls[i].As<Tumble>() != null)
        {
            rigs[i].As<VehicleRig>().stance.Reattach();
            rigs[i].As<VehicleRig>().sync();
            falls[i] = default(Variant);
            if (!(cameras.Count == 0))
            {
                cameras[i].As<ChaseCamera>().initialized = false;
            }
        }
    }

    // Rider poses and tire sweeps encode coordinates out to ±32768 m.
    // Leave space for contacts, cameras and smoothing at the far perimeter.
    // Everyone shares the same frame, even on a camp or a late join.
    internal const double RoomHalfWidth = 30_720;
    private bool OpenRoom => session is RoomRide { playing: true };
    private double HalfWidth => OpenRoom ? RoomHalfWidth : HALF_WIDTH;
    internal double AreaExtent => HalfWidth - 4.0;

    public bool inside_area(Vector2 p)
    {
        if (!p.IsFinite()) return false;
        if (!session.playing && !compact && !training && @event.kind == RideEvents.FREE) return true;
        Vector2 d = (p - area_center).Abs();
        return Math.Max(d.X, d.Y) < AreaExtent;
    }

    public void boundary(Machine m)
    {
        Vector3 relative = m.p - new Vector3(area_center.X, 0.0f, area_center.Y);
        double limit = HalfWidth;
        if (Math.Max(Math.Abs(relative.X), Math.Abs(relative.Z)) < limit - 120.0)
        {
            return;
        }
        if (status_time < .3)
        {
            notify_user(session.playing ? "Edge of riding area    /    Turn back" : "Compact map edge    /    Pause → Map size → Open");
        }
        foreach (int axis in new int[] { 0, 2 })
        {
            double direction = Math.Sign(relative[axis]);
            double gap = limit - Math.Abs(relative[axis]);
            if (gap < 0.0)
            {
                var component87451 = m.p;
                component87451[axis] += (float)(direction * gap);
                m.p = component87451;
                var component87506 = m.v;
                component87506[axis] = (float)(direction * Math.Min(-1.0, m.v[axis] * direction));
                m.v = component87506;
            }
            else if (gap < 85.0 && m.v[axis] * direction > 0.0)
            {
                var component87686 = m.v;
                component87686[axis] = (float)(direction * Math.Min(m.v[axis] * direction, Math.Sqrt(34.0 * gap)));
                m.v = component87686;
            }
        }
    }
}
