using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;
using static System.Math;
using Report = Godot.Collections.Dictionary;

namespace Slipcrest.Runtime;

/// <summary>Rides machines into stones and logs on firm level ground.</summary>
public partial class HitsFixture : RefCounted
{
    private const double Dt = 1.0 / 120;
    private static readonly Lazy<LandmarkModel> Nature = new(() => new("nature"));
    private readonly WorldContacts _world = new();

    /// <summary>A natural piece, turned and scaled until it sticks out by a height. With a
    /// weight for each cubic metre it lies loose.</summary>
    private static void Lay(LandmarkSolids solids, string part, double height, Vector3 at, float yaw, float weight, uint key = 1)
    {
        var solid = Array.Find(Nature.Value.Solids, s => s.Part == part);
        var up = solid.Turn.Transposed() * Vector3.Up;
        float top = solid.At.Y + (up.Abs() * solid.Half).Dot(Vector3.One) + solid.Radius, size = (float)height / top;
        var turn = new Basis(Vector3.Up, yaw);
        var pose = new Transform3D(turn.Scaled(Vector3.One * size), at - turn * (solid.At with { Y = 0 }) * size);
        var block = LandmarkSolids.Lay(solid, pose);
        if (weight == 0)
        {
            solids.Add(block);
            return;
        }
        var body = Fragment.Split(Nature.Value, Nature.Value.Parts[part], part is "log0" or "stump")[0];
        float cube = size * size * size;
        solids.Add(key, 0, new((pose.Basis * body.Turn).Orthonormalized(), pose * body.Middle), weight * body.Volume * cube, weight * cube * size * size * body.Build, [block]);
    }

    /// <summary>One machine at a speed over one thing. Aside is how far left of its middle that lies.</summary>
    public Report Hit(int kind, string part, double height, double speed, float aside, float yaw, double seconds, bool log = false, float weight = 0)
    {
        using var sand = new HandlingPatch { soft = .12 };
        sand.reseed(0);
        const float where = 9;
        var solids = new LandmarkSolids();
        if (height > 0) Lay(solids, part, height, new(aside, 0, where), yaw, weight);
        solids.Settle();
        var rubble = sand.soil.Rubble = new(sand.soil, solids);
        using var m = Machine.Create(sand, kind);
        m.spawn(Vector2.Zero, 0);
        m.v = Vector3.Back * (float)speed;
        m.gear = speed > 22 ? 5 : speed > 14 ? 4 : speed > 8 ? 3 : 2;
        foreach (var w in m.physics.Wheels) w.speed = speed / w.radius;
        double rest = m.p.Y, high = 0, low = speed, hardest = 0, nose = 0, dive = 0, lean = 0, met = -1, fell = -1, before = speed, late = 0;
        var past = new Vector3[7];
        string lines = "";
        int count = (int)(seconds * 120);
        for (int i = 0; i < count; i++)
        {
            double pace = m.v.Dot(m.basis.Z);
            var v = m.v;
            m.step(Dt, Clamp(.3 + (speed - pace) * .35, 0, 1), 0, 0, 0, 0, false);
            _world.Contact(m.physics, sand.soil);
            sand.settle(Dt);
            // The first tick that changes the way by more than riding does.
            if (met < 0 && (m.v - v).Length() > .25 && i > 10) (met, before) = (i * Dt, v.Length());
            for (int k = 6; k > 0; k--) past[k] = past[k - 1];
            past[0] = m.v + Vector3.Up * (float)(9.81 * i * Dt);
            if (i > 24) hardest = Max(hardest, (past[0] - past[6]).Length());
            high = Max(high, m.p.Y - rest);
            if (i > count / 2) late = Max(late, (m.v - v).Length());
            if (met >= 0 && i * Dt < met + .8) low = Min(low, new Vector2(m.v.X, m.v.Z).Length());
            nose = Max(nose, Mathf.RadToDeg(Asin(m.basis.Z.Y)));
            dive = Min(dive, Mathf.RadToDeg(Asin(m.basis.Z.Y)));
            lean = Max(lean, Mathf.RadToDeg(Acos(Clamp(m.basis.Y.Y, -1, 1))));
            if (fell < 0 && m.crash_count > 0) fell = i * Dt;
            if (log && (m.p.Z > where - 3.5 && m.p.Z < where + 4 || seconds > 6))
                lines += $"\n   {i * Dt:0.000} z {m.p.Z - where,6:0.00} y {m.p.Y - rest,6:0.00} v {m.v.X,6:0.0} {m.v.Y,6:0.0} {m.v.Z,6:0.0} spin {m.physics.Spin.X,5:0.0} {m.physics.Spin.Y,5:0.0} {m.physics.Spin.Z,5:0.0} nose {Mathf.RadToDeg(Asin(m.basis.Z.Y)),4:0} " +
                    string.Join(" ", m.physics.Wheels.ToArray().Select(w => $"[{w.compression:0.00} {w.hop,5:0.0} {w.force / 1000,5:0.0} {w.speed * w.radius,5:0.0}{(w.contact ? "" : "a")}]")) + (m.crash_count > 0 ? " F" : "")
                    + (rubble.Stones.Length > 0 ? $" stone {rubble.Stones[0].At:0.00} v {rubble.Stones[0].Velocity:0.0} w {rubble.Stones[0].Spin:0.0} bed {rubble.Stones[0].Bed:0.00}" : "");
        }
        var flown = rubble.Stones.Length > 0 ? rubble.Stones[0].At - solids.Bodies[0].Pose.Origin : Vector3.Zero;
        return new()
        {
            ["away"] = new Vector2(flown.X, flown.Z).Length(), ["flown"] = flown, ["mass"] = solids.Bodies.Length > 0 ? solids.Bodies[0].Mass : 0, ["rests"] = rubble.Stones.Length == 0 || !rubble.Stones[0].Moves,
            ["low"] = met < 0 ? speed : low, ["before"] = before, ["high"] = high, ["hit"] = hardest, ["nose"] = nose, ["dive"] = dive, ["lean"] = lean, ["fell"] = fell >= 0, ["met"] = met, ["late"] = late,
            ["at"] = m.p.Z - where, ["finite"] = m.p.IsFinite(), ["log"] = lines
        };
    }

    private sealed partial class Slant : HandlingPatch
    {
        internal double Rise;
        public override double @base(double x, double z) => x * Rise;
    }

    /// <summary>The mean speed of a machine that stands on stones on a slope with the lever held,
    /// four seconds after it was set down.</summary>
    public double Stand(int kind, double height, float pitch, double rise)
    {
        using var sand = new Slant { soft = .12, Rise = rise };
        sand.reseed(0);
        var solids = new LandmarkSolids();
        for (int i = 0; i < 135; i++)
        {
            float x = (i % 9 - 4) * pitch, z = (i / 9 - 7) * pitch;
            Lay(solids, "stone0", height, new(x, (float)(x * rise), z), i * 1.3f, 0);
        }
        solids.Settle();
        sand.soil.Rubble = new(sand.soil, solids);
        using var m = Machine.Create(sand, kind);
        m.spawn(Vector2.Zero, 0);
        m.p += Vector3.Up * (float)(height + .1);
        m.physics.Parked = false;
        double way = 0;
        for (int i = 0; i < 6 * 120; i++)
        {
            m.step(Dt, 0, 0, 0, 0, 0, true);
            _world.Contact(m.physics, sand.soil);
            sand.settle(Dt);
            if (i >= 4 * 120) way += m.v.Length() * Dt;
        }
        return way / 2;
    }

    /// <summary>The loose pieces of the island and how many of them share a name. Then Long Beach: how many
    /// slabs of beach rock lie on the strip along the water, and how many behind it.</summary>
    public Report Laid()
    {
        var solids = Groundwork.Solids;
        var (model, _, pieces) = Groundwork.Pieces;
        var shapes = Strewn.Shapes(model);
        var names = new HashSet<uint>();
        int twins = 0, strip = 0, behind = 0;
        foreach (ref readonly var body in solids.Bodies) if (!names.Add(body.Key)) twins++;
        foreach (var piece in pieces)
        {
            var at = piece.Pose.Origin;
            if (at.X < 1900 || at.Z is < -1700 or > 1900 || !shapes[piece.Shape].StartsWith("beachrock")) continue;
            double inland = Island.Inland(at.X, at.Z);
            if (inland is > 0 and < 30) strip++;
            else if (inland is >= 30 and < 90) behind++;
        }
        return new() { ["bodies"] = solids.Bodies.Length, ["twins"] = twins, ["strip"] = strip, ["behind"] = behind };
    }
}
