using Godot;
using Slipcrest.Gameplay;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;

namespace Slipcrest.Runtime;

/// <summary>Reads the island for tests and rides across it with the same
/// contacts, water and solver as the game.</summary>
public partial class IslandFixture : RefCounted
{
    private const double Dt = 1.0 / 120;

    public double Height(Vector2 p) => Island.Height(p.X, p.Y);
    public double Share(Vector2 p, int soil) => Island.Share(p.X, p.Y, (Soil)soil);
    public double Shares(Vector2 p) => Enumerable.Range(0, 8).Sum(k => Share(p, k));
    public double Moisture(Vector2 p) => Island.Moisture(p.X, p.Y);
    public double Standing(Vector2 p) => Island.Standing(p.X, p.Y);
    public Vector2 Shore(Vector2 p) => Island.Shore(p.X, p.Y);
    public Vector2 Flow(Vector2 p) => Island.Flow(p.X, p.Y);
    public Color Tint(Vector2 p) => Island.Tint(p.X, p.Y);
    public double Tide(double t) => Sea.Tide(t);
    public double SeaLevel(Vector2 p, double t) =>
        Sea.Elevation(p.X, p.Y, Height(p), Shore(p).X, Shore(p).Y, t, out _);
    public double Spill(Vector2 p, double t)
    {
        Sea.Elevation(p.X, p.Y, Height(p), Shore(p).X, Shore(p).Y, t, out double spill);
        return spill;
    }

    /// <summary>Draws the survey for shaders without a loading screen.</summary>
    public static void Survey() => IslandMaps.Ensure();

    /// <summary>Level and white water of the swell alone, on any coast.</summary>
    public Vector2 Wave(double run, double side, double depth, double height, double t) =>
        new((float)Swell.Level(run, side, depth, height, t, out double spill), (float)spill);
    public double Level(Vector2 p, double t) => Water.Level(p.X, p.Y, t);
    public double Slope(Vector2 p) => Island.Slope(p.X, p.Y);
    public double Wear(Vector2 p) => Island.Wear(p.X, p.Y);
    public double Line(Vector2 p) => Island.Line(p.X, p.Y);
    public double Grip(Sand sand, Vector2 p) => sand.soil.Grip(p.X, p.Y, default);
    public double Depth(Sand sand, Vector2 p) => sand.soil.Water(p.X, p.Y, sand.height(p.X, p.Y)).Depth;
    public Vector2 Bed(Sand sand, Vector2 p) => sand.sheet(p.X, p.Y);
    public int RoomStart(FriendLink link, int site) => link.Launch(site);

    /// <summary>A point on Long Beach, a number of metres inland of the mean waterline.</summary>
    public static Vector2 Strand(float z, float inland)
    {
        var at = Places.Get(Places.Beach).At;
        float low = at.X - 400, high = at.X + 700;
        for (int i = 0; i < 30; i++)
        {
            float x = (low + high) / 2;
            if (Island.Shore(x, z).X > inland) low = x;
            else high = x;
        }
        return new(low, z);
    }

    /// <summary>The nearest point to this one that lies a number of metres inland.</summary>
    public static Vector2 Offing(Vector2 p, float inland)
    {
        for (int i = 0; i < 60; i++)
        {
            var climb = new Vector2(Island.Shore(p.X + 6, p.Y).X - Island.Shore(p.X - 6, p.Y).X,
                Island.Shore(p.X, p.Y + 6).X - Island.Shore(p.X, p.Y - 6).X);
            p += .5f * (inland - Island.Shore(p.X, p.Y).X) * climb.Normalized();
        }
        return p;
    }

    /// <summary>The nearest level spot whose lake or stream is this deep and runs at
    /// least so fast. A new bake may move a river, but never this answer.</summary>
    public static Vector2 Pool(Vector2 near, double depth, double pace)
    {
        for (int i = 0; i < 20000; i++)
        {
            var p = near + Vector2.FromAngle(i * 2.39996323f) * (2 * MathF.Sqrt(i));
            if (Abs(Island.Standing(p.X, p.Y) - Island.Height(p.X, p.Y) - depth) < .06
                && Island.Slope(p.X, p.Y) < .09 && Island.Flow(p.X, p.Y).Length() >= pace) return p;
        }
        throw new InvalidOperationException($"No water {depth} m deep near {near}");
    }

    /// <summary>The middle cell of the tile near The Blow that stands most in the
    /// wind, or lies most in the lee of a crest.</summary>
    public static Vector2I Windswept(bool crest)
    {
        var at = Places.Get(Places.Blow).At;
        const double side = SoilGrid.Side * SoilGrid.Pitch, step = 8;
        double best = double.NegativeInfinity;
        Vector2I found = default;
        for (int i = -80; i <= 80; i++)
            for (int j = -80; j <= 80; j++)
            {
                var key = new Vector2I((int)(at.X / side) + i, (int)(at.Y / side) + j);
                double x = (key.X + .5) * side, z = (key.Y + .5) * side, h = Island.Height(x, z);
                double rise = h - Island.Height(x - step * StormFront.X, z - step * StormFront.Z);
                double fall = h - Island.Height(x + step * StormFront.X, z + step * StormFront.Z);
                double score = crest ? rise + fall : -rise - Abs(rise + fall);
                if (score > best) (best, found) = (score, key);
            }
        return found * SoilGrid.Side + Vector2I.One * (SoilGrid.Side / 2);
    }

    public int Count => Trail.All.Length;
    public double Metres => Trail.All.Sum(t => t.Length);
    public string Label(int id) => Trail.All[id].Name;
    public double Length(int id) => Trail.All[id].Length;
    public Vector2 Point(int id, double station) => Trail.All[id].At((float)station);

    /// <summary>Follow a line at a steady pace and report how it went.</summary>
    public GDict Ride(Vector2[] line, int model, double pace, double limit = 60, bool under = false)
    {
        using var sand = new Sand();
        using var scenery = new DesertMap();
        using var rider = Machine.Create(sand, model);
        using var riders = new GArray { rider };
        var nose = line[1] - line[0];
        rider.spawn(line[0], Atan2(nose.X, nose.Y));
        if (under) rider.physics.Spawn(sand.soil, line[0], Atan2(nose.X, nose.Y), sand.soil.Base(line[0].X, line[0].Y, -100));
        int goal = 1, tick = 0;
        string trace = "";
        double air = 0, buried = 0, sunk = 0, jolt = 0, off = 0, wet = 0;
        for (; tick < limit * 120 && goal < line.Length && rider.crash_count == 0; tick++)
        {
            var p = new Vector2(rider.p.X, rider.p.Z);
            var leg = line[goal] - line[goal - 1];
            var ahead = line[goal] - p;
            if (ahead.Length() < 2.2f || leg.Dot(ahead) < 0)
            {
                goal++;
                continue;
            }
            off = Max(off, Abs(leg.Normalized().Cross(p - line[goal - 1])));
            // Aim a little way down the line, further at speed.
            float left = Max(6, rider.v.Length() * .55f);
            var aim = line[goal];
            for (int k = goal; k < line.Length; k++)
            {
                aim = line[k];
                left -= line[k].DistanceTo(k == goal ? p : line[k - 1]);
                if (left < 0) break;
            }
            nose = new Vector2(rider.basis.Z.X, rider.basis.Z.Z).Normalized();
            double turn = nose.AngleTo(aim - p), speed = rider.v.Dot(rider.basis.Z), target = pace / (1 + 1.8 * Abs(turn));
            // Brake for the bends in the next stretch, like anyone who can see them.
            float way = ahead.Length();
            for (int k = goal; k < line.Length - 1 && way < 40; k++)
            {
                var next = line[k + 1] - line[k];
                double bend = Abs((line[k] - line[k - 1]).AngleTo(next)) / next.Length();
                target = Min(target, Sqrt(3 / Max(bend, .002) + 4 * way));
                way += next.Length();
            }
            scenery.follow(sand, riders);
            var before = rider.v;
            rider.step(Dt, Clamp((target - speed) * .30 + .22, 0, 1), Clamp((speed - target) * .2, 0, .8), Clamp(2.2 * turn, -1, 1), 0, 0, false);
            scenery.contact(rider);
            sand.settle(Dt);
            if (!rider.p.IsFinite()) break;
            jolt = Max(jolt, (rider.v - before).Length());
            air = Max(air, rider.air);
            wet = Max(wet, Depth(sand, p));
            if (tick % 120 == 0) trace += $" {goal}:{speed:0.0}/{target:0.0}/{Mathf.RadToDeg(turn):0}{(rider.bogged ? "b" : "")}{(rider.grounded ? "" : "a")}";
            sunk = Max(sunk, sand.soil.Base(rider.p.X, rider.p.Z, rider.p.Y) - rider.p.Y);
            if (sand.soil.Under(rider.p.X, rider.p.Z, rider.p.Y)) buried += Dt;
        }
        return new()
        {
            ["done"] = goal >= line.Length, ["goal"] = goal, ["seconds"] = tick * Dt, ["crashes"] = rider.crash_count, ["air"] = air, ["off"] = off,
            ["sunk"] = sunk, ["under"] = buried, ["jolt"] = jolt, ["wet"] = wet, ["at"] = rider.p, ["finite"] = rider.p.IsFinite(), ["trace"] = trace
        };
    }

    /// <summary>Ride straight out to sea. Returns the seconds and metres ridden
    /// past the last ground the tires touched, the speed at the end, and whether
    /// the machine was brought back to shore. Wait shifts the clock of the waves. A
    /// log gives one line per half second.</summary>
    public GDict PutToSea(int model, float z, float speed, float gas, float turn, double seconds, bool log, int tread = 0, double wait = 0)
    {
        using var sand = new Sand(7) { sky_offset = wait };
        using var rider = Machine.Create(sand, model, new Godot.Collections.Array { tread });
        Vector2 start = Strand(z, 45), sea = Strand(z, -20) - start;
        rider.spawn(start, Atan2(sea.X, sea.Y));
        rider.v = new Vector3(sea.X, 0, sea.Y).Normalized() * speed;
        rider.gear = speed > 22 ? 5 : speed > 14 ? 4 : 2;
        foreach (var w in rider.physics.Wheels) w.speed = speed / w.radius;
        double afloat = 0, low = 9, air = 0;
        var left = Vector3.Zero;
        bool lost = false;
        string lines = "";
        for (int tick = 0; tick < seconds * 120 && !lost && rider.crash_count == 0; ++tick)
        {
            double bed = sand.height(rider.p.X, rider.p.Z), level = Level(new(rider.p.X, rider.p.Z), sand.soil.SeaClock);
            rider.step(Dt, gas, 0, level - bed > 1 ? turn : 0, 0, 0, false);
            if (level - bed > 1.2)
            {
                if (afloat == 0) left = rider.p;
                afloat += Dt;
                low = Min(low, rider.p.Y - level);
                if (!rider.grounded) air += Dt;
            }
            var (before, pace) = (rider.p, rider.v.Length());
            lost = rider.SeekShore(Dt);
            sand.settle(Dt);
            if (lost) { rider.p = before; rider.v = Vector3.Back * pace; }
            if (log && tick % 60 == 59) lines += $" {rider.v.Length():0.0}/{level - bed:0.0}/{before.Y - level:+0.00;-0.00}{(rider.grounded ? "" : "a")}";
        }
        return new() { ["time"] = afloat, ["distance"] = afloat > 0 ? (rider.p - left).Length() : 0, ["speed"] = rider.v.Length(),
            ["lost"] = lost, ["low"] = low, ["air"] = air, ["falls"] = rider.crash_count, ["log"] = lines, ["at"] = rider.p };
    }
}
