using Godot;
using Slipcrest.Camera;
using Slipcrest.World;
using Slipcrest.Simulation.Terrain;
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

    // Remember a firm landing per rider. Only sinking brings a machine back:
    // one that still has speed is skimming or punching through a wave. This
    // works for a stopped or crashed machine as well as one under power.
    internal bool SeekShore(double dt)
    {
        if (p.Y > 3.0)
        {
            _stranding.Flooding = 0;
            return false;
        }
        var at = new Vector2(p.X, p.Z);
        if (grounded && disabled == 0 && p.Y - com > .58 &&
            (!_stranding.Landing.HasValue || at.DistanceSquaredTo(_stranding.Landing.Value) > 9))
        {
            if (sand.soil.Height(p.X, p.Z) > .52 && sand.soil.Support(p.X, p.Z).Y > .96f &&
                sand.soil.Forest.Clear(at, (float)(physics.BodyReach + physics.BodyRadius)) &&
                BluffField.Clear(p, (float)(physics.BodyReach + physics.BodyRadius)))
                _stranding.Landing = at;
        }
        double level = Surf.Level(p.X, p.Z, sand.soil.SeaClock);
        double under = level - p.Y;
        double carried = Smooth(4, 9, new Vector2(v.X, v.Z).Length());
        _stranding.Flooding = Max(0, _stranding.Flooding + dt * (under > .08 ? 1 - carried : -2));
        if (under < .59 + .6 * carried && _stranding.Flooding < .45) return false;
        var home = _stranding.Landing;
        if (!home.HasValue || at.DistanceSquaredTo(home.Value) > 150 * 150 ||
            sand.soil.Height(home.Value.X, home.Value.Y) < .44)
            home = NearestBeach(at);
        var heading = home.Value - at;
        spawn(home.Value, Atan2(heading.X, heading.Y));
        return true;
    }

    // A loaded marker, eroded rut or airborne start may have no usable
    // history. Start inland of the last sandbar and search both ways
    // along the beach, skipping reefs, tidal channels and steep ground.
    private Vector2 NearestBeach(Vector2 from)
    {
        for (int i = 0; i < 80; i++)
        {
            float x = from.X + (i % 2 == 0 ? -1 : 1) * ((i + 1) / 2) * 10;
            float z = Max(from.Y, Coast.Shelf);
            for (int k = 0; k < 4; k++)
            {
                float offset = Coast.Sample(x, z).Y - 20;
                z -= offset;
                if (Abs(offset) < 2) break;
            }
            if (Coast.Sample(x, z).X < -.12 || sand.soil.Height(x, z) < .52) continue;
            if (sand.soil.Support(x, z).Y > .95f && sand.soil.Forest.Clear(new(x, z), 3)
                && BluffField.Clear(new(x, 1.5f, z), 3)) return new(x, z);
        }
        return Places.Get(Places.Beach).At;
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
        notify_user((active > 1 ? $"P{i + 1}   /   " : "") + "Deep water    /    Back on shore");
    }
}
