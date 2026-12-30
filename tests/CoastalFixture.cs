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
            scenery.follow(sand, riders);
            rider.step(dt, gas, brake, steer, 0, 0, false);
            var before = rider.p;
            scenery.contact(rider);
            if (before != rider.p || rider.SeekShore(dt)) return Fail("obstruction or deep water");
            sand.settle(dt);
        }
        return Fail("time limit");
    }

    /// <summary>Ride straight out to sea. Returns the seconds and metres ridden
    /// past the last ground the tires touched, the speed at the end, and whether
    /// the machine was brought back to shore. Wait shifts the clock of the waves. A log gives one line per half second.</summary>
    public Godot.Collections.Dictionary PutToSea(int model, float x, float speed, float gas, float turn, double seconds, bool log, int tread = 0, double wait = 0)
    {
        using var sand = new Sand(7) { sky_offset = wait };
        using var rider = Machine.Create(sand, model, new Godot.Collections.Array { tread });
        var start = Strand(x, 45);
        rider.spawn(start, PI);
        rider.v = new(0, 0, -speed);
        rider.gear = speed > 22 ? 5 : speed > 14 ? 4 : 2;
        foreach (var w in rider.physics.Wheels) w.speed = speed / w.radius;
        const double dt = 1.0 / 120;
        double afloat = 0, low = 9, air = 0;
        var left = Vector3.Zero;
        bool lost = false;
        string lines = "";
        int tick = 0;
        for (; tick < seconds * 120 && !lost && rider.crash_count == 0; ++tick)
        {
            double bed = sand.height(rider.p.X, rider.p.Z), level = Surf.Level(rider.p.X, rider.p.Z, sand.soil.SeaClock);
            rider.step(dt, gas, 0, level - bed > 1 ? turn : 0, 0, 0, false);
            bool deep = level - bed > 1.2;
            if (deep)
            {
                if (afloat == 0) left = rider.p;
                afloat += dt;
                low = Min(low, rider.p.Y - level);
                if (!rider.grounded) air += dt;
            }
            var before = rider.p;
            var pace = rider.v.Length();
            lost = rider.SeekShore(dt);
            sand.settle(dt);
            if (lost) { rider.p = before; rider.v = Vector3.Back * pace; }
            if (log && tick % 60 == 59) lines += $" {rider.v.Length():0.0}/{level - bed:0.0}/{before.Y - level:+0.00;-0.00}{(rider.grounded ? "" : "a")}";
        }
        return new() { ["time"] = afloat, ["distance"] = afloat > 0 ? (rider.p - left).Length() : 0, ["speed"] = rider.v.Length(),
            ["lost"] = lost, ["low"] = low, ["air"] = air, ["falls"] = rider.crash_count, ["log"] = lines, ["at"] = rider.p };
    }

    public int RoomStart(FriendLink link, int site) => link.Launch(site);
    public double Depth(Sand sand, Vector2 p) => sand.soil.Water(p.X, p.Y, sand.height(p.X, p.Y)).Depth;
    /// <summary>Level and white water of the swell alone, on any coast.</summary>
    public Vector2 Wave(double run, double side, double depth, double height, double t) =>
        new((float)Swell.Level(run, side, depth, height, t, out double spill), (float)spill);
    public double Level(Vector2 p, double t) => Surf.Level(p.X, p.Y, t);
    public Vector2 Exposure(Vector2 p) => Coast.Exposure(p.X, p.Y);
    public Vector2 MaterialAt(Vector2 p) => Coast.Sample(p.X, p.Y);
}
