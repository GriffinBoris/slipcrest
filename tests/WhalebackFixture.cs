using Godot;
using Slipcrest.Simulation.Terrain;
using GArray = Godot.Collections.Array;
using static System.Math;

namespace Slipcrest.Runtime;

/// <summary>Traverse the open saddle at control speed, then with a wide
/// throttle. The longer trace keeps trees, rocks and deep water active.</summary>
public partial class WhalebackFixture : RefCounted
{
    private static Vector2 Ridge => CoastDrops.Sites[2];

    public string Descent(int model, bool fast) =>
        Drive(model, 412, Ridge, Ridge.Y - 388, fast ? 60 : 18, true);

    public string Crossing(int model, int seed, bool north)
    {
        var razor = Machine.SITES[2].AsVector2();
        var beach = CoastalFixture.Strand(razor.X, 22);
        return north ? Drive(model, seed, razor, beach.Y, 18, false)
                     : Drive(model, seed, beach, razor.Y, 18, false);
    }

    private static string Drive(int model, int seed, Vector2 start, float end, int target, bool descent)
    {
        using var sand = new Sand(seed);
        using var scenery = new DesertMap();
        var wild = Drops.scout(sand);
        using var rider = Machine.Create(sand, model);
        using var riders = new GArray { rider };
        int sign = Sign(end - start.Y);
        rider.spawn(start, sign < 0 ? PI : 0);
        const double dt = 1.0 / 120;
        double gas = 0, brake = 0, steer = 0, strike = 0, longest = 0;
        float offset = 0, peak = 0;
        bool water = false;
        string Route() => $"{model}, seed {seed}, {start.Y:0} to {end:0}, target {target} m/s";
        string Fail(string why) => $"{Route()} {why} at {rider.p}, {rider.v.Length():0.0} m/s";
        for (int tick = 0; tick < 172 * 120; ++tick)
        {
            if ((tick & 3) == 0)
            {
                var p = new Vector2(rider.p.X, rider.p.Z);
                offset = Max(offset, Abs(p.X - start.X));
                float speed = new Vector2(rider.v.X, rider.v.Z).Length();
                peak = Max(peak, speed);
                if (!p.IsFinite() || !rider.v.IsFinite() || rider.crash_count > 0 || offset > 6)
                    return Fail("lost the route");
                if (tick > 1200 && speed < .44 && gas > .98) return Fail("stuck");
                if (sign * (p.Y - end) >= 0 && rider.grounded)
                {
                    GD.Print($"  rig {Route()} in {tick * dt:0.0}s, peak {peak:0.0} m/s, " +
                        $"offset {offset:0.00} m, {rider.launch_count} jumps, longest {longest:0.0} m, " +
                        $"peak tire impact {strike:0.0} m/s");
                    if (!descent) return water ? "" : Fail("missed the ford");
                    if (target == 18 && (rider.launch_count > 0 || strike > 6))
                        return Fail("hard landing at trail speed");
                    if (target > 18 && (longest < 18 || strike > 19))
                        return Fail("lost the fast line or harsh landing");
                    return "";
                }
                if (!descent && !water && p.Y < -2200)
                    water = sand.soil.Water(p.X, p.Y, sand.height(p.X, p.Y)).Depth > .03;
                // Pure pursuit with a speed-dependent lookahead. No impulses,
                // changes to suspension or corrections to the vehicle's pose.
                var nose = new Vector2(rider.basis.Z.X, rider.basis.Z.Z).Normalized();
                var aim = new Vector2(start.X - p.X, (5 + speed * .68f) * sign);
                steer = Clamp(2 * Sin(nose.AngleTo(aim)) * Max(24, speed * speed) / (aim.Length() * 8.4), -1, 1);
                gas = Clamp((target - speed) * .285 + .26, 0, 1);
                brake = Clamp((speed - target) * .17, 0, .72);
            }
            scenery.follow(sand, wild, riders);
            rider.step(dt, gas, brake, steer, 0, 0, false);
            if (rider.grounded) strike = Max(strike, rider.physics.LandingSpeed);
            longest = Max(longest, rider.last_distance);
            var before = rider.p;
            scenery.contact(rider);
            if (before != rider.p || rider.SeekShore(dt)) return Fail("hit scenery or submerged");
            sand.settle(dt);
        }
        return Fail("timed out");
    }
}
