using Godot;
using Slipcrest.Simulation.Terrain;
using GArray = Godot.Collections.Array;
using static System.Math;

namespace Slipcrest.Runtime;

public partial class CoastalFixture : RefCounted
{
    // An independent route through the two passes. Aim for a fixed
    // distance above the swash and use the same input path as a rider.
    public static Vector2 Strand(float x, float distance)
    {
        double a = x * Tau / 16368;
        double shore = -2580 + 121 * Sin(5 * a) - 45 * Sin(12 * a) + 18 * Sin(24 * a) + 7 * Sin(53 * a);
        return new(x, (float)shore + distance);
    }

    public string Traverse(int model, bool east, float lane)
    {
        int sign = east ? 1 : -1;
        Vector2 At(float x) => Strand(x, lane);
        using var sand = new Sand(east ? 412 : 19);
        using var scenery = new DesertMap();
        var wild = Drops.scout(sand);
        using var rider = Machine.Create(sand, model);
        using var riders = new GArray { rider };
        var start = At(-sign * 940);
        var forward = At(start.X + 4 * sign) - start;
        rider.spawn(start, Atan2(forward.X, forward.Y));
        const double dt = 1.0 / 120;
        double gas = 0, brake = 0, steer = 0;
        float deviation = 0, peak = 0;
        string Side() => $"bay model {model}, {(east ? "east" : "west")}, lane {lane:0} m";
        string Fail(string reason) => $"{Side()}, {reason} at {rider.p}, speed {rider.v.Length():0.0}";
        for (int tick = 0; tick < 220 * 120; ++tick)
        {
            if ((tick & 3) == 0)
            {
                var p = new Vector2(rider.p.X, rider.p.Z);
                deviation = Max(deviation, Abs(p.Y - At(p.X).Y));
                float speed = Max(1, new Vector2(rider.v.X, rider.v.Z).Length());
                peak = Max(peak, speed);
                if (!p.IsFinite() || rider.crash_count > 0 || deviation > 6) return Fail("lost the beach");
                if (p.X * sign >= 940)
                {
                    GD.Print($"Crossed {Side()} in {tick * dt:0.0} s, {peak:0.0} m/s, max error {deviation:0.00} m");
                    return "";
                }
                float target = 24;
                float look = 4 + speed * .54f;
                var nose = new Vector2(rider.basis.Z.X, rider.basis.Z.Z).Normalized();
                var aim = At(p.X + sign * look) - p;
                steer = Clamp(2 * Sin(nose.AngleTo(aim)) * Max(22, speed * speed) / (aim.Length() * 9.3), -1, 1);
                gas = Clamp((target - speed) * .265 + .26, 0, 1);
                brake = Clamp((speed - target) * .177, 0, .81);
            }
            scenery.follow(sand, wild, riders);
            rider.step(dt, gas, brake, steer, 0, 0, false);
            var before = rider.p;
            scenery.contact(rider);
            if (before != rider.p || rider.SeekShore(dt)) return Fail("obstruction or deep water");
            sand.settle(dt);
        }
        return Fail("time limit");
    }

    public int RoomStart(FriendLink link, int site) => link.Launch(site);
    public double Depth(Sand sand, Vector2 p) => sand.soil.Water(p.X, p.Y, sand.height(p.X, p.Y)).Depth;
    public double Level(Vector2 p, double t) => Surf.Level(p.X, p.Y, t);
    public Vector2 Exposure(Vector2 p) => Coast.Exposure(p.X, p.Y);
    public Vector2 MaterialAt(Vector2 p) => Coast.Sample(p.X, p.Y);
}
