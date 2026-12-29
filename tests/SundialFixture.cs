using Godot;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

// This fixture is compiled only into Debug. Use the production contours,
// contact proxies and wheel solver for both directions on every route.
public partial class SundialFixture : RefCounted
{
    public int Count => SundialTrail.All.Length;
    public float Metres => SundialTrail.All.Sum(trail => trail.Length);
    public string Label(int id) => SundialTrail.All[id].Name;
    public float Length(int id) => SundialTrail.All[id].Length;
    public Vector2 Point(int id, float at) => SundialTrail.All[id].At(at);
    public double Depth(Vector2 point) => TerrainField.SedimentDepth(point.X, point.Y);

    public string Clearance(int seed)
    {
        using var sand = new Sand(seed);
        using var scenery = new DesertMap();
        var wild = Drops.scout(sand);
        using var rider = Machine.Create(sand, 4);
        using var riders = new GArray { rider };
        foreach (var trail in SundialTrail.All)
        {
            for (float at = 0; at < trail.Length; at += 3)
            {
                var p = trail.At(at);
                float h = (float)sand.@base(p.X, p.Y);
                rider.p = new(p.X, h + .9f, p.Y);
                scenery.follow(sand, wild, riders);
                var dir = trail.Forward(at);
                var overlap = scenery.obstacles.Deepest(rider.p, new(dir.X, 0, dir.Y), 3, 1.5,
                    scenery.obstacles.Obstacle(p));
                if (overlap.W > 0) return $"{trail.Name} blocked {overlap.W:0.00} m at {p}";
                if (TerrainField.Trail(p.X, p.Y) > 1.4) return $"{trail.Name} missing grade at {p}";
                var q = trail.At(at + 2);
                if (Abs(sand.@base(q.X, q.Y) - h) > .58) return $"{trail.Name} step at {p}";
            }
        }
        return "";
    }

    // Look ahead down the actual centerline. Ease off before a bend
    // using v²/r at the apex and a 2.65 m/s² braking allowance.
    public string Drive(int id, int model, bool reverse)
    {
        var trail = SundialTrail.All[id];
        Vector2 Ahead(float distance) => trail.At(reverse ? trail.Length - distance : distance);
        using var sand = new Sand(reverse ? 412 : 0);
        using var scenery = new DesertMap();
        var wild = Drops.scout(sand);
        using var rider = Machine.Create(sand, model);
        using var riders = new GArray { rider };
        var nose = Ahead(5) - Ahead(0);
        rider.spawn(Ahead(0), Atan2(nose.X, nose.Y));
        var timer = new TrailRun();
        TrailRun.Result? finish = null;
        float station = reverse ? trail.Length : 0, peak = 0, progress = 0;
        double gas = 0, brake = 0, turn = 0;
        const double dt = 1.0 / 120;
        string Fail(string why) => $"{trail.Name} model {model} reverse {reverse}, {progress:0} m {rider.p}: {why}";
        for (int tick = 0; tick < (trail.Length / 4 + 20) * 120; tick++)
        {
            if (tick % 6 == 0)
            {
                var position = new Vector2(rider.p.X, rider.p.Z);
                var result = timer.Sample(position, new Vector2(rider.v.X, rider.v.Z).Length(), dt * 6);
                if (result != null)
                {
                    if (finish != null) return Fail("duplicate finish");
                    finish = result;
                }
            }
            if ((tick & 3) == 0)
            {
                var p = new Vector2(rider.p.X, rider.p.Z);
                station = trail.Project(p, station - 26, station + 26, out float offset);
                progress = reverse ? trail.Length - station : station;
                peak = Max(peak, offset);
                if (rider.crash_count != 0 || !p.IsFinite() || offset > 6) return Fail("lost line");
                if (progress > trail.Length - 4.5f)
                {
                    if (finish is not { } pass || pass.Id != id || pass.Reverse != reverse ||
                        !(pass.Seconds > 0 && pass.Seconds < tick * dt)) return Fail("missed timing line");
                    GD.Print($"Drive {id + 1:00} {model} {(reverse ? "return" : "out")} {progress:0} m {tick * dt:0.0} s max deviation {peak:0.00} m");
                    return "";
                }
                float speed = Max(1, new Vector2(rider.v.X, rider.v.Z).Length());
                nose = new Vector2(rider.basis.Z.X, rider.basis.Z.Z).Normalized();
                float reach = 3 + speed * .61f;
                float error = nose.AngleTo(Ahead(progress + reach) - p);
                double goal = reverse ? 23 : 24;
                ReadOnlySpan<float> horizon = [0, .64f, 1.5f, 2.1f];
                foreach (float span in horizon)
                {
                    float sample = speed * span, at = progress + sample;
                    var a = Ahead(at);
                    var b = Ahead(at + 9);
                    var c = Ahead(at + 18);
                    if (c.DistanceTo(b) < 1) continue;
                    double curve = Abs((b - a).AngleTo(c - b)) / 9;
                    goal = Min(goal, Sqrt(4.1 / Max(.0001, curve) + sample * 5.3));
                }
                goal = Max(6, goal);
                turn = Clamp(2 * Sin(error) * Max(22, speed * speed) / (reach * 9.3), -1, 1);
                gas = Clamp((goal - speed) * .265 + .26, 0, 1);
                brake = Clamp((speed - goal) * .177, 0, .81);
            }
            scenery.follow(sand, wild, riders);
            rider.step(dt, gas, brake, turn, 0, 0, false);
            var before = rider.p;
            scenery.contact(rider);
            if (before != rider.p) return Fail("scenery collision");
            sand.settle(dt);
        }
        return Fail("time limit");
    }
}
