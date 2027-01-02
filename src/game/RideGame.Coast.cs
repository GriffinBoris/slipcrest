using Godot;
using Slipcrest.Camera;
using Slipcrest.World;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Runtime;

public partial class Machine
{
    private struct Stranding
    {
        internal Vector2? Landing;
        internal double Flooding;
    }

    private Stranding _stranding;

    // Remember the last dry ground of each rider. Only sinking brings a machine
    // back: one that still has speed is skimming, and a wave that breaks over it
    // drains again. A fall is seen to its end first.
    internal bool SeekShore(double dt)
    {
        if (sand.soil.Under(p.X, p.Z, p.Y)) return false;
        var at = new Vector2(p.X, p.Z);
        // At the middle of the body, however low the weight sits in it.
        double under = sand.soil.WaterCalm(p.X, p.Z) - physics.Middle.Y;
        if (grounded && disabled == 0 && !(_stranding.Landing?.DistanceSquaredTo(at) <= 9) && Landing(at))
            _stranding.Landing = at;
        double carried = Smooth(4, 9, new Vector2(v.X, v.Z).Length());
        _stranding.Flooding = Max(0, _stranding.Flooding + dt * (under > .08 ? 1 - carried : -2));
        if (disabled > 0 ? _stranding.Flooding < 2 : under < .59 + .6 * carried && _stranding.Flooding < .45) return false;
        ReturnToLand();
        return true;
    }

    // Level enough to stand on, clear of trees, and out of reach of the next wave.
    private bool Landing(Vector2 at) => sand.soil.Height(at.X, at.Y) > sand.soil.WaterLevel(at.X, at.Y) + .4
        && sand.soil.Support(at.X, at.Y).Y > .93f && Groundwork.Forest.Clear(at, (float)(physics.BodyReach + physics.BodyRadius));

    /// <summary>Whether it is in a tunnel or a cave, with rock or a lid above it.</summary>
    internal bool Roofed => sand.soil.Under(p.X, p.Z, p.Y) && Groundwork.Passage(p.X, p.Z)!.Roofed(p.X, p.Z);

    /// <summary>Whether a rider who asks for a reset stands in water.</summary>
    internal bool Afloat => !sand.soil.Under(p.X, p.Z, p.Y) && sand.soil.WaterLevel(p.X, p.Z) > sand.soil.Height(p.X, p.Z) + .35;

    internal void ReturnToLand()
    {
        var at = new Vector2(p.X, p.Z);
        // The tide may have come in since, or the ride began on the water.
        var home = _stranding.Landing is { } last && Landing(last) ? last : NearestLand(at);
        var heading = home - at;
        spawn(home, Atan2(heading.X, heading.Y));
    }

    private Vector2 NearestLand(Vector2 from)
    {
        for (int i = 1; i < 6000; i++)
        {
            var p = from + Vector2.FromAngle(i * 2.4f) * Mathf.Sqrt(i) * 14;
            if (Places.Contains(p) && Landing(p)) return p;
        }
        return Places.All[0].At;
    }
}

public partial class RideGame
{
    private void ReturnToShore(int i, Machine m)
    {
        if (session is RoomRide room && session.playing)
        {
            room.unhook(this);
            room.discontinuity(this);
        }
        else tow.release();
        if (i >= active) return;
        hunt.reset(i);
        atlas.CancelTrail(i);
        @event.recover(i, new Vector2(m.p.X, m.p.Z));
        replay.discontinuity();
        clear_fall(i);
        if (i < cameras.Count) cameras[i].As<ChaseCamera>().initialized = false;
        notify_user((active > 1 ? $"P{i + 1}   /   " : "") + "Deep water    /    Back on dry ground");
    }
}
