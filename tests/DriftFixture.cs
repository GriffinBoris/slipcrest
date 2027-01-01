using Godot;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;
using static System.Math;
using GDict = Godot.Collections.Dictionary;

namespace Slipcrest.Runtime;

/// <summary>The sand around the ship in the dunes for tests.</summary>
public partial class DriftFixture : RefCounted
{
    private const double Dt = 1.0 / 120;

    public Vector3 Lie(double seconds, long seed) => Drifts.Lie(seconds, seed, true);
    public double Height(Vector2 p, Vector3 lie) => Drifts.Height(p.X, p.Y, lie);
    /// <summary>The middle of the picture, then cosine and sine of its turn.</summary>
    public Vector4 Place => Drifts.Place;

    /// <summary>A point so far to her left and toward her bow.</summary>
    public Vector2 At(Vector2 p) => Ship.At + new Vector2((float)(p.X * Cos(Ship.Yaw) + p.Y * Sin(Ship.Yaw)), (float)(p.Y * Cos(Ship.Yaw) - p.X * Sin(Ship.Yaw)));
    private static readonly Landmarks.Site Ship = Array.Find(Landmarks.Sites, site => site.Model == "tamarind");

    /// <summary>The least room in the hold between the deck and the sand wherever that moves.</summary>
    public double Headroom()
    {
        double least = 99;
        for (double z = -40; z < 0; z += .5)
            for (double x = -5.5; x <= 5.5; x += .5)
            {
                var p = At(new((float)x, (float)z));
                double one = Height(p, Vector3.Right), two = Height(p, Vector3.Up), three = Height(p, Vector3.Back), bed = Island.Height(p.X, p.Y);
                if (Max(one, Max(two, three)) - Min(one, Min(two, three)) < .05) continue;
                if (Groundwork.Passage(p.X, p.Y) is { } passage && passage.Floor(p.X, p.Y, out double floor, out _) && bed + one < floor - .6)
                least = Min(least, floor - .52 - bed - Max(one, Max(two, three)));
            }
        return least;
    }

    /// <summary>When the sand next begins to move and when it lies still again.</summary>
    public Vector2 Next(double seconds, long seed)
    {
        double from = -1;
        for (double t = seconds; t < seconds + 36000; t += 2)
        {
            bool moves = Lie(t, seed).DistanceTo(Lie(t + 2, seed)) > 1e-4;
            if (moves && from < 0) from = t;
            if (!moves && from >= 0) return new((float)from, (float)t);
        }
        return new(-1, -1);
    }

    /// <summary>The fastest that the sand rises or falls anywhere between two times, in
    /// metres a second, and the most that it changes in all.</summary>
    public Vector2 Pace(Vector2 between, long seed)
    {
        double fast = 0, far = 0;
        Vector3 first = Lie(between.X, seed), last = Lie(between.Y, seed);
        var place = Place;
        for (int z = -78; z <= 78; z += 2)
            for (int x = -38; x <= 38; x += 2)
            {
                var p = new Vector2(place.X + x * place.Z + z * place.W, place.Y - x * place.W + z * place.Z);
                far = Max(far, Abs(Height(p, last) - Height(p, first)));
                double before = Height(p, first);
                for (double t = between.X + 2; t <= between.Y; t += 2)
                {
                    double now = Height(p, Lie(t, seed));
                    fast = Max(fast, Abs(now - before) / 2);
                    before = now;
                }
            }
        return new((float)fast, (float)far);
    }

    /// <summary>A machine stands still while the sand moves under it. Returns how far its
    /// height over the sand strays once it has settled, how far it went and what became of it.</summary>
    public GDict Stand(int model, Vector2 at, double yaw, long seed, Vector2 between, bool under = false)
    {
        using var sand = new Sand((int)seed) { fronts = true, sky_offset = between.X - 3 };
        sand.settle(Dt);
        using var scenery = new DesertMap();
        using var rider = Machine.Create(sand, model);
        using var riders = new Godot.Collections.Array { rider };
        if (under) rider.physics.Spawn(sand.soil, at, yaw, -100);
        else rider.spawn(at, yaw);
        double rest = 0, strayed = 0, began = 0, jolt = 0;
        for (int tick = 0; tick < (between.Y - between.X + 5) * 120; tick++)
        {
            scenery.follow(sand, riders);
            var before = rider.v;
            rider.step(Dt, 0, 0, 0, 0, 0, true);
            scenery.contact(rider);
            sand.settle(Dt);
            double over = rider.p.Y - sand.soil.Height(rider.p.X, rider.p.Z, rider.p.Y);
            if (tick == 300) (rest, began) = (over, rider.p.Y);
            if (tick <= 300) continue;
            strayed = Max(strayed, Abs(over - rest));
            jolt = Max(jolt, (rider.v - before).Length());
        }
        return new()
        {
            ["strayed"] = strayed, ["lifted"] = rider.p.Y - began, ["jolt"] = jolt, ["crashes"] = rider.crash_count,
            ["drift"] = new Vector2(rider.p.X, rider.p.Z).DistanceTo(at), ["upright"] = (double)rider.basis.Y.Y
        };
    }
}
