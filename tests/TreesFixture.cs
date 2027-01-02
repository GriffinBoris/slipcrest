using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;
using static System.Math;
using Report = Godot.Collections.Dictionary;

namespace Slipcrest.Runtime;

/// <summary>Rides machines into trees on firm level ground.</summary>
public partial class TreesFixture : RefCounted
{
    private const double Dt = 1.0 / 120;
    private readonly WorldContacts _world = new();

    /// <summary>A tree that is so thick where a machine hits it.</summary>
    private static void Grow(LandmarkSolids solids, string wood, double thick, Vector3 at, uint key = 2)
    {
        float radius = (float)thick / 2;
        if (wood is "palm" or "tree" or "bush")
            Timber.Plant(solids, key, -1, wood, new(Basis.FromScale(Vector3.One * radius / (wood == "palm" ? .235f : wood == "tree" ? .27f : .36f)), at));
        else if (wood == "dead") Timber.Plant(solids, key, -1, new(at, Vector3.Up, 34 * radius, radius, .022f), Timber.Dead);
        else Timber.Plant(solids, key, -1, new(at, Vector3.Up, 72 * radius, radius, .0124f), wood == "pine" ? Timber.Pine : Timber.Alder);
    }

    /// <summary>A machine at a speed across a trunk that has come down, a share of its length from its foot.</summary>
    public Report Follow(int kind, double thick, double speed, float share, bool log)
    {
        using var sand = new HandlingPatch { soft = .12 };
        sand.reseed(0);
        const float where = 9;
        var solids = new LandmarkSolids();
        Grow(solids, "pine", thick, default);
        solids.Settle();
        var rubble = sand.soil.Rubble = new(sand.soil, solids);
        rubble.Fell(0, 9 * Vector3.Left, 100, 9);
        for (int i = 0; i < 1200 && rubble.Stones[0].Moves; i++) rubble.Step((float)Dt);
        var stone = rubble.Stones[0];
        float before = stone.At.X, length = solids.Blocks[solids.Bodies[1].First].Half.Y * 4;
        stone.At += new Vector3(length * (.5f - share), 0, where);
        rubble.Put(stone);
        using var m = Machine.Create(sand, kind);
        m.spawn(new Vector2(before, 0), 0);
        m.v = Vector3.Back * (float)speed;
        m.gear = speed > 22 ? 5 : speed > 14 ? 4 : speed > 8 ? 3 : 2;
        foreach (var w in m.physics.Wheels) w.speed = speed / w.radius;
        double rest = m.p.Y, high = 0, low = speed, nose = 0, dive = 0;
        bool fell = false;
        string lines = "";
        for (int i = 0; i < (int)((where / speed + 2) * 120); i++)
        {
            m.step(Dt, Clamp(.3 + (speed - m.v.Dot(m.basis.Z)) * .35, 0, 1), 0, 0, 0, 0, false);
            _world.Contact(m.physics, sand.soil);
            sand.settle(Dt);
            high = Max(high, m.p.Y - rest);
            low = Min(low, new Vector2(m.v.X, m.v.Z).Length());
            nose = Max(nose, Mathf.RadToDeg(Asin(m.basis.Z.Y)));
            dive = Min(dive, Mathf.RadToDeg(Asin(m.basis.Z.Y)));
            fell |= m.crash_count > 0;
            if (log && m.p.Z > where - 3 && m.p.Z < where + 5)
                lines += $"\n   {i * Dt:0.000} z {m.p.Z - where,6:0.00} y {m.p.Y - rest,6:0.00} v {m.v.X,6:0.0} {m.v.Y,6:0.0} {m.v.Z,6:0.0} spin {m.physics.Spin.X,5:0.0} {m.physics.Spin.Y,5:0.0} {m.physics.Spin.Z,5:0.0}{(fell ? " F" : "")} tree {rubble.Stones[0].At:0.00} v {rubble.Stones[0].Velocity:0.0} w {rubble.Stones[0].Spin:0.00} bed {rubble.Stones[0].Bed:0.00}";
        }
        var block = solids.Blocks[solids.Bodies[1].First + 1];
        return new()
        {
            ["low"] = low, ["high"] = high, ["nose"] = nose, ["dive"] = dive, ["fell"] = fell, ["at"] = m.p.Z - where, ["log"] = lines, ["mass"] = solids.Bodies[1].Mass,
            ["moved"] = rubble.Stones[0].At.DistanceTo(stone.At), ["rest"] = stone.At.Y, ["tall"] = stone.At.Y + stone.Turn.Y.Y * (block.At.Y - solids.Bodies[1].Pose.Origin.Y) + block.Radius
        };
    }

    /// <summary>Fell so many trees of each wood all over the island, one at a time: how many seconds half of them and
    /// the slowest one took to come to rest, and how far the farthest went.</summary>
    public Report Fall(int each, float pace, ulong seed)
    {
        using var sand = new Sand();
        var rng = new RandomNumberGenerator { Seed = seed };
        var bodies = Groundwork.Solids.Bodies.ToArray();
        var times = new List<double>();
        float far = 0;
        foreach (var wood in Woods)
        {
            int[] all = [.. Enumerable.Range(0, bodies.Length).Where(i => bodies[i].Wood == wood && !Groundwork.Solids.Left(i))];
            for (int n = 0; n < each; n++)
            {
                int tree = all[rng.Randi() % all.Length], t = 0;
                var rubble = new Rubble(sand.soil, Groundwork.Solids);
                Break(rubble, tree, Vector3.Back.Rotated(Vector3.Up, rng.RandfRange(0, Mathf.Tau)), pace);
                for (; t < 30 * 120 && rubble.Moving > 0; t++) rubble.Step((float)Dt);
                times.Add(t / 120.0);
                var stone = rubble.Stones[0];
                var went = stone.At - bodies[stone.Body].Pose.Origin;
                far = Math.Max(far, new Vector2(went.X, went.Z).Length());
            }
        }
        times.Sort();
        return new() { ["trees"] = times.Count, ["half"] = times[times.Count / 2], ["most"] = times[^1], ["far"] = far };
    }

    /// <summary>A tree breaks while somebody keeps what a replay shows: how far that is from how it was, and in how
    /// many of the ticks before it broke it does not stand.</summary>
    public Report Recall()
    {
        using var sand = new HandlingPatch { soft = .12 };
        sand.reseed(0);
        var solids = new LandmarkSolids();
        Grow(solids, "pine", .3, default);
        solids.Settle();
        var rubble = sand.soil.Rubble = new(sand.soil, solids);
        var was = new List<Rubble.Stone>();
        const int breaks = 120, ticks = 900;
        for (int t = 0; t < ticks; t++)
        {
            if (t == breaks) Break(rubble, 0, Vector3.Back, 6);
            was.Add(rubble.Read(0));
            rubble.Step((float)Dt);
        }
        float off = 0;
        int down = 0;
        for (int t = 0; t < ticks; t++)
        {
            var then = rubble.Then(ticks - t)[0];
            if (t < breaks && !rubble.Laid(then)) down++;
            if (t > breaks) off = Math.Max(off, then.At.DistanceTo(was[t].At) + (then.Turn.Y - was[t].Turn.Y).Length());
        }
        return new() { ["down"] = down, ["off"] = off, ["lies"] = !rubble.Stones[0].Moves };
    }

    /// <summary>One machine at a speed into a tree. Aside is how far left of its middle that stands.</summary>
    public Report Ram(int kind, string wood, double thick, double speed, float aside, double seconds, bool log)
    {
        using var sand = new HandlingPatch { soft = .12 };
        sand.reseed(0);
        const float where = 6;
        var solids = new LandmarkSolids();
        if (thick > 0) Grow(solids, wood, thick, new(aside, 0, where));
        solids.Settle();
        var rubble = sand.soil.Rubble = new(sand.soil, solids);
        using var m = Machine.Create(sand, kind);
        m.spawn(Vector2.Zero, 0);
        m.v = Vector3.Back * (float)speed;
        m.gear = speed > 22 ? 5 : speed > 14 ? 4 : speed > 8 ? 3 : 2;
        foreach (var w in m.physics.Wheels) w.speed = speed / w.radius;
        double rest = m.p.Y, high = 0, low = speed, nose = 0, dive = 0, lean = 0, broke = -1, lies = -1, landed = -1, fell = -1, yaw = 0, before = speed, after = speed;
        string lines = "";
        int count = (int)(seconds * 120);
        for (int i = 0; i < count; i++)
        {
            double pace = m.v.Dot(m.basis.Z);
            var v = m.v;
            m.step(Dt, Clamp(.3 + (speed - pace) * .35, 0, 1), 0, 0, 0, 0, false);
            _world.Contact(m.physics, sand.soil);
            sand.settle(Dt);
            if (broke < 0 && rubble.Stones.Length > 0) (broke, before, after) = (i * Dt, v.Length(), m.v.Length());
            if (broke >= 0)
            {
                ref readonly var trunk = ref rubble.Stones[0];
                if (landed < 0 && Abs(trunk.Turn.Y.Y) < .25) landed = i * Dt - broke;
                if (lies < 0 && !trunk.Moves) lies = i * Dt - broke;
            }
            high = Max(high, m.p.Y - rest);
            if (broke < 0 || i * Dt < broke + .8) low = Min(low, new Vector2(m.v.X, m.v.Z).Length());
            nose = Max(nose, Mathf.RadToDeg(Asin(m.basis.Z.Y)));
            dive = Min(dive, Mathf.RadToDeg(Asin(m.basis.Z.Y)));
            lean = Max(lean, Mathf.RadToDeg(Acos(Clamp(m.basis.Y.Y, -1, 1))));
            if (Abs(m.physics.Spin.Y) > Abs(yaw)) yaw = m.physics.Spin.Y;
            if (fell < 0 && m.crash_count > 0) fell = i * Dt;
            if (log && i % 2 == 0)
                lines += $"\n   {i * Dt:0.000} z {m.p.Z - where,6:0.00} y {m.p.Y - rest,6:0.00} v {m.v.X,6:0.0} {m.v.Y,6:0.0} {m.v.Z,6:0.0} spin {m.physics.Spin.X,5:0.0} {m.physics.Spin.Y,5:0.0} {m.physics.Spin.Z,5:0.0}" + (m.crash_count > 0 ? " F" : "")
                    + (rubble.Stones.Length > 0 ? $" tree {rubble.Stones[0].At:0.00} up {rubble.Stones[0].Turn.Y:0.00} v {rubble.Stones[0].Velocity:0.0} w {rubble.Stones[0].Spin:0.00} bed {rubble.Stones[0].Bed:0.00} still {rubble.Stones[0].Still}" : "");
        }
        var report = new Report
        {
            ["broke"] = broke, ["before"] = before, ["after"] = after, ["low"] = low, ["high"] = high, ["nose"] = nose, ["dive"] = dive, ["lean"] = lean, ["yaw"] = yaw, ["fell"] = fell >= 0,
            ["at"] = m.p.Z - where, ["landed"] = landed, ["lies"] = lies, ["finite"] = m.p.IsFinite(), ["log"] = lines, ["mass"] = thick > 0 ? solids.Bodies[0].Mass : 0
        };
        if (rubble.Stones.Length == 0) return report;
        var stone = rubble.Stones[0];
        (report["bursts"], report["tilt"], report["top"]) = (solids.Left(stone.Body), Mathf.RadToDeg(Acos(Clamp(stone.Turn.Y.Y, -1, 1))), stone.Turn.Y);
        report["slid"] = stone.At - solids.Bodies[stone.Body].Pose.Origin;
        return report;
    }
}
