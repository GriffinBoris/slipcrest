using Godot;
using Slipcrest.Gameplay;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Simulation.Terrain;
using System.Runtime.InteropServices;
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
    public Vector2 Shore(Vector2 p) => new((float)Island.Inland(p.X, p.Y), (float)Island.Swell(p.X, p.Y));
    public Vector2 Flow(Vector2 p) => Island.Flow(p.X, p.Y);
    public Color Tint(Vector2 p) => Island.Tint(p.X, p.Y);
    public double Tide(double t) => Sea.Tide(t);
    private static Swell At(Vector2 p, double t) => Sea.At(p.X, p.Y, Island.Height(p.X, p.Y), Island.Shore(p.X, p.Y), t);
    public double SeaLevel(Vector2 p, double t) => At(p, t).Level;
    public double Spill(Vector2 p, double t) => At(p, t).Spill;
    public double Carry(Vector2 p, double t) => At(p, t).Carry;
    /// <summary>Middle and thickness of the lip that hangs over a place, then its two speeds.</summary>
    public Vector4 Lip(Vector2 p, double t)
    {
        var lip = Sea.Lip(p.X, p.Y, Island.Height(p.X, p.Y), Island.Shore(p.X, p.Y), t);
        return new((float)lip.Level, (float)lip.Thick, (float)lip.Carry, (float)lip.Drop);
    }

    /// <summary>Whether the game draws the sea for an eye that looks along this yaw, 50 degrees to
    /// either side.</summary>
    public bool SeaDrawn(Vector3 eye, double yaw) => new SeaSight().Open(eye, Vector2.FromAngle((float)yaw), .643f);
    /// <summary>Whether that eye sees calm water there, every quarter degree and five metres.</summary>
    public bool SeaSeen(Vector3 eye, double yaw) => Enumerable.Range(-200, 401).AsParallel().Any(i =>
    {
        var (sin, cos) = SinCos(yaw + i * PI / 720);
        double steepest = double.NegativeInfinity;
        for (double away = 2; away < 7000 && steepest < 0; away += 5)
        {
            double high = Island.Height(eye.X + cos * away, eye.Z + sin * away);
            if (high < -.3 && -eye.Y / away > steepest) return true;
            steepest = Max(steepest, (high - eye.Y) / away);
        }
        return false;
    });

    /// <summary>Height and length of the outbreak of the great geyser that is nearest to a time.</summary>
    public Vector2 Outbreak(double t) => Geyser.Nearest(Geyser.Vents[0], t) is var now ? new((float)now.High, (float)now.Lasts) : default;
    /// <summary>The geysers, the great one first: place, height, seconds from one outbreak
    /// to the next and the time of the first one.</summary>
    public GArray Vents() => new(Geyser.Vents.Select(v => (Variant)new GArray { v.At, v.High, v.Every, v.First }));
    /// <summary>Speed of the water that flies past a point, then its share of the air.</summary>
    public Vector4 Jet(Vector3 at, double t)
    {
        var jet = Geyser.At(at, t) is { Share: > 0 } hot ? hot : Cataract.At(at, t);
        return new(jet.Motion.X, jet.Motion.Y, jet.Motion.Z, (float)jet.Share);
    }

    /// <summary>Draws the survey for shaders without a loading screen.</summary>
    public static void Survey() => IslandMaps.Ensure();

    /// <summary>Level, white water and pace of the swell alone, on a bed that falls evenly.</summary>
    public Vector3 Wave(double run, double side, double depth, double slope, double height, double t)
    {
        var swell = Swell.At(run, side, new(depth, depth, depth + 24 * slope, slope), height, t);
        return new((float)swell.Level, (float)swell.Spill, (float)swell.Carry);
    }
    /// <summary>Thickness of the lip it throws there, how far its middle hangs over
    /// still water and its two speeds.</summary>
    public Vector4 Hang(double run, double side, double depth, double slope, double height, double t)
    {
        var lip = Swell.Thrown(run, side, new(depth, depth, depth + 24 * slope, slope), height, t);
        return new((float)lip.Thick, (float)lip.Level, (float)lip.Carry, (float)lip.Drop);
    }
    public double Level(Vector2 p, double t) => Water.Level(p.X, p.Y, t);
    public double Slope(Vector2 p) => Island.Slope(p.X, p.Y);
    public double Wear(Vector2 p) => Island.Wear(p.X, p.Y);
    public double Line(Vector2 p) => Island.Line(p.X, p.Y);
    public double Grip(Sand sand, Vector2 p) => sand.soil.Grip(p.X, p.Y, default);
    public double Depth(Sand sand, Vector2 p) => sand.soil.Water(p.X, p.Y, sand.height(p.X, p.Y)).Depth;
    public Vector2 Bed(Sand sand, Vector2 p) => sand.sheet(p.X, p.Y);

    /// <summary>A point on Long Beach, a number of metres inland of the mean waterline.</summary>
    public static Vector2 Strand(float z, float inland)
    {
        var at = Places.Get(Places.Beach).At;
        float low = at.X - 400, high = at.X + 700;
        for (int i = 0; i < 30; i++)
        {
            float x = (low + high) / 2;
            if (Island.Inland(x, z) > inland) low = x;
            else high = x;
        }
        return new(low, z);
    }

    /// <summary>The nearest point to this one that lies a number of metres inland.</summary>
    public static Vector2 Offing(Vector2 p, float inland)
    {
        for (int i = 0; i < 60; i++)
        {
            p += (float)(.5 * (inland - Island.Inland(p.X, p.Y))) * Island.Ashore(p.X, p.Y);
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

    /// <summary>What a machine that is towed runs into between a start and some metres
    /// past its gate, as metres to the left and ahead. No tow holds a line exactly.</summary>
    public Vector2[] Blocked(int length)
    {
        using var sand = new Sand();
        using var map = new DesertMap();
        using var machine = Machine.Create(sand, Machine.UTILITY);
        var hits = new List<Vector2>();
        for (float x = -5; x <= 5; x += .5f)
            for (float z = -2; z <= RescueTrial.Goal(length) + 12; z += .5f)
            {
                machine.spawn(RescueTrial.Start(length) + new Vector2(x, z), 0);
                var before = machine.p;
                map.contact(machine);
                if (before.DistanceTo(machine.p) > .001f) hits.Add(new(x, z));
            }
        return [.. hits];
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

    public GArray Sheets() => new(Island.Sheets.Select(sheet => (Variant)sheet));

    /// <summary>The line in the survey that starts nearest to a place, named or not.</summary>
    public static Vector2[] Worn(Vector2 from)
    {
        var bytes = Godot.FileAccess.GetFileAsBytes("res://assets/island/tracks.bin");
        var counts = MemoryMarshal.Cast<byte, int>(bytes);
        var points = MemoryMarshal.Cast<byte, Vector3>(bytes.AsSpan(4 * (1 + counts[0])));
        Vector2[] best = [];
        for (int i = 1, at = 0; i <= counts[0]; at += counts[i++])
        {
            var line = points.Slice(at, counts[i]);
            if (best.Length == 0 || from.DistanceTo(new(line[0].X, line[0].Y)) < from.DistanceTo(best[0])) best = [.. line.ToArray().Select(p => new Vector2(p.X, p.Y))];
        }
        return best;
    }

    public int Count => Trail.All.Length;
    public double Metres => Trail.All.Sum(t => t.Length);
    public string Label(int id) => Trail.All[id].Name;
    public double Length(int id) => Trail.All[id].Length;
    public Vector2 Point(int id, double station) => Trail.All[id].At((float)station);

    /// <summary>How many stamps of tracks come through a beacon that also carries a full roster and a start.</summary>
    public int Stamps()
    {
        using var round = new ChallengeSession { Owner = 1, Kind = 6 };
        for (int id = 1; id <= 10; ++id) round.Sick[id] = true;
        byte[] packet = round.Beacon(0, 0, 0, 1, 0, false, default);
        RoomRide.AdvertiseStart(packet, Places.Beach);
        var (crew, late) = (new TrailBook(), new TrailBook());
        const int every = (1 << TrailBook.Most) - 1;
        late.Merge(packet, every);
        if (late.Joint > 0) return 0;
        for (int id = 0; id < TrailBook.Most; ++id) crew.Record(new(id, false, 60), 0);
        crew.Advertise(packet);
        late.Merge(packet, every);
        return late.Joint;
    }

    /// <summary>Follow a line at a steady pace and report how it went.</summary>
    public GDict Ride(Vector2[] line, int model, double pace, double limit = 60, bool under = false) => Drive(line, model, pace, limit, under, 0, 0, 0, 120);

    /// <summary>The same in a ride of its own, from a time on its clock and at a speed. The trace
    /// has an entry every so many ticks.</summary>
    public GDict Drive(Vector2[] line, int model, double pace, double limit, bool under, int seed, double clock, float rush, int beat)
    {
        using var sand = new Sand(seed) { fronts = true, sky_offset = clock };
        sand.settle(Dt);
        using var scenery = new DesertMap();
        using var rider = Machine.Create(sand, model);
        using var riders = new GArray { rider };
        var nose = line[1] - line[0];
        rider.spawn(line[0], Atan2(nose.X, nose.Y));
        if (under) rider.physics.Spawn(sand.soil, line[0], Atan2(nose.X, nose.Y), sand.soil.Base(line[0].X, line[0].Y, -100));
        if (rush > 0)
        {
            rider.v = rider.basis.Z * rush;
            rider.gear = rush > 22 ? 5 : rush > 14 ? 4 : 3;
            foreach (var w in rider.physics.Wheels) w.speed = rush / w.radius;
        }
        int goal = 1, tick = 0, since = 999;
        string trace = "", jumps = "";
        var (left_at, left_with) = (rider.p, rider.v);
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
            // Every flight: where it began, how fast, its seconds, metres and drop, and how hard it ended.
            if (rider.grounded && since > 30 && since < 999)
            {
                var flown = rider.p - left_at;
                jumps += $" [{left_at.X:0},{left_at.Z:0} {left_with.Length():0.0}m/s {since * Dt:0.00}s {new Vector2(flown.X, flown.Z).Length():0.0}m {flown.Y:0.0} hit {(rider.v - before).Length():0.0} {-before.Y:0.0}]";
            }
            if (rider.grounded) (since, left_at, left_with) = (0, rider.p, rider.v);
            else if (since < 999) since++;
            air = Max(air, rider.air);
            wet = Max(wet, Depth(sand, p));
            if (tick % beat == 0) trace += (beat < 120 ? $"\n      {tick * Dt:0.00}s {rider.p.X:0.0},{rider.p.Y:0.00},{rider.p.Z:0.0} up {rider.basis.Y.Y:0.00} nose {rider.basis.Z.Y:0.00}" : "") + $" {goal}:{speed:0.0}/{target:0.0}/{Mathf.RadToDeg(turn):0}{(rider.bogged ? "b" : "")}{(rider.grounded ? "" : "a")}";
            sunk = Max(sunk, sand.soil.Base(rider.p.X, rider.p.Z, rider.p.Y) - rider.p.Y);
            if (sand.soil.Under(rider.p.X, rider.p.Z, rider.p.Y)) buried += Dt;
        }
        return new()
        {
            ["done"] = goal >= line.Length, ["goal"] = goal, ["seconds"] = tick * Dt, ["crashes"] = rider.crash_count, ["air"] = air, ["off"] = off,
            ["sunk"] = sunk, ["under"] = buried, ["jolt"] = jolt, ["wet"] = wet, ["at"] = rider.p, ["finite"] = rider.p.IsFinite(), ["trace"] = trace, ["jumps"] = jumps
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
        double afloat = 0, low = 9, air = 0, tug = 0;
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
            tug = Max(tug, rider.physics.Tug);
            var (before, pace) = (rider.p, rider.v.Length());
            lost = rider.SeekShore(Dt);
            sand.settle(Dt);
            if (lost) { rider.p = before; rider.v = Vector3.Back * pace; }
            if (log && tick % 60 == 59) lines += $" {rider.v.Length():0.0}/{level - bed:0.0}/{before.Y - level:+0.00;-0.00}{(rider.grounded ? "" : "a")}";
        }
        return new() { ["time"] = afloat, ["distance"] = afloat > 0 ? (rider.p - left).Length() : 0, ["speed"] = rider.v.Length(),
            ["lost"] = lost, ["low"] = low, ["air"] = air, ["tug"] = tug, ["up"] = rider.basis.Y.Y, ["nose"] = rider.basis.Z.Y, ["falls"] = rider.crash_count, ["log"] = lines, ["at"] = rider.p };
    }

    /// <summary>How deep calm water may be around a machine that stands in it before it is
    /// brought back to shore.</summary>
    public double Wades(int model)
    {
        using var sand = new Sand(7);
        using var rider = Machine.Create(sand, model);
        var at = Strand(-300, -40);
        rider.spawn(at, 0);
        rider.basis = Basis.Identity;
        for (double depth = .3; depth < 2; depth += .005)
        {
            rider.p = new(at.X, (float)(sand.soil.WaterCalm(at.X, at.Y) - depth + rider.com), at.Y);
            for (int tick = 0; tick < 60; ++tick)
                if (rider.SeekShore(Dt)) return depth;
        }
        return 2;
    }

    /// <summary>Hold a course and a throttle into the waves until the rider falls or the
    /// time is up. Returns the falls, the lowest the machine's own up came, the highest
    /// it rose over the tide, how far the water took it ashore and the longest jump.</summary>
    public GDict Meet(int model, Vector2 from, Vector2 course, float speed, float gas, double clock, double seconds, bool log = false)
    {
        using var sand = new Sand(7) { sky_offset = clock };
        using var rider = Machine.Create(sand, model);
        double heading = Atan2(course.X, course.Y), up = 1, rise = -9, air = 0, tug = 0, fell = -1;
        rider.spawn(from, heading);
        double level = Level(from, clock), start = Island.Inland(from.X, from.Y);
        if (speed > 6) rider.p = new(from.X, (float)Max(rider.p.Y, level + .3), from.Y);
        rider.v = new Vector3(course.X, 0, course.Y) * speed;
        rider.gear = speed > 22 ? 5 : speed > 14 ? 4 : 2;
        rider.parked = false;
        foreach (var w in rider.physics.Wheels) w.speed = speed / w.radius;
        string lines = "";
        for (int tick = 0; tick < seconds * 120; ++tick)
        {
            double turn = Mathf.Wrap(heading - Atan2(rider.basis.Z.X, rider.basis.Z.Z), -PI, PI);
            rider.step(Dt, gas, 0, Clamp(-2 * turn, -1, 1), 0, 0, false);
            sand.settle(Dt);
            up = Min(up, rider.basis.Y.Y);
            rise = Max(rise, rider.p.Y - Tide(clock + tick * Dt));
            air = Max(air, rider.air);
            tug = Max(tug, rider.physics.Tug);
            if (fell < 0 && rider.crash_count > 0) fell = tick * Dt;
            if (log && tick % 12 == 0)
            {
                var at = new Vector2(rider.p.X, rider.p.Z);
                lines += $"\n  {tick * Dt:0.0} v {rider.v.X:0.0},{rider.v.Y:0.0},{rider.v.Z:0.0} up {rider.basis.Y.Y:0.00} over water {rider.p.Y - Level(at, sand.soil.SeaClock):0.0} deep {Level(at, sand.soil.SeaClock) - Height(at):0.0} spill {Spill(at, sand.soil.SeaClock):0.0} carry {Carry(at, sand.soil.SeaClock):0.0} lip {Lip(at, sand.soil.SeaClock).Y:0.00} {(rider.grounded ? "" : "a")}{(fell >= 0 ? "F" : "")}";
            }
        }
        return new()
        {
            ["fell"] = fell, ["up"] = up, ["rise"] = rise, ["air"] = air, ["tug"] = tug, ["ashore"] = Island.Inland(rider.p.X, rider.p.Z) - start,
            ["at"] = rider.p, ["finite"] = rider.p.IsFinite(), ["log"] = lines
        };
    }
}
