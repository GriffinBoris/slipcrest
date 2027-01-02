using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;
using static System.Math;
using Report = Godot.Collections.Dictionary;

namespace Slipcrest.Runtime;

/// <summary>Tunnels and the solids of the landmarks, first on a plain made-up hill
/// and then on the island.</summary>
public partial class PassageFixture : RefCounted
{
    // Forty metres of hill over a slope.
    private static double Hill(double x, double z) => 20 + 3 * Sin(x * .05) + .04 * z + 24 * Exp(-(x * x + z * z * .3) / 3200);

    private static Passage Tunnel()
    {
        Passage.Station[] Curve(int n, Func<double, (double X, double Z)> at, double half, double high, double arch, Func<double, double> rise) =>
            [.. Enumerable.Range(0, n).Select(i => i / (n - 1.0)).Select(t => new Passage.Station(at(t).X, at(t).Z, rise(t), half, high, arch))];
        float[] Relief(int n, double tall) => [.. Enumerable.Range(0, ((n - 1) * Passage.Along + 1) * (Passage.Across + 1)).Select(i => (float)(tall * Sin(i * .37) * Sin(i * .0131)))];
        var road = Curve(91, t => (-90 + 180 * t, 12 * Sin(t * 7)), 4, 5, .5, t => -2 * Sin(PI * t));
        var side = Curve(21, t => (road[45].X + 6 * t, road[45].Z + 40 * t), 3, 4, .4, _ => 0);
        var deck = Curve(11, t => (-150 + 20 * t, 80), 2, 0, 0, _ => 5);
        return new([new("road", road, Passage.End.Hill, Passage.End.Hill, Relief(91, .12)), new("side", side, Passage.End.Joined, Passage.End.Level, Relief(21, .05)),
                new("deck", deck, Passage.End.Level, Passage.End.Hill, Relief(11, 0))],
            [new(-84, road[3].Z, 1, 0, 9, 4.3, 0, 0), new(side[^1].X, side[^1].Z - 3, 0, 1, 4, 4, 1, 6)], Hill);
    }

    /// <summary>The largest step of the floor between points a centimetre apart, and
    /// how far both mouths lie from the hill.</summary>
    public Report Floors()
    {
        var passage = Tunnel();
        var random = new Random(5);
        double step = 0, grade = 0;
        int inside = 0;
        for (int i = 0; i < 400000; i++)
        {
            double x = -92 + 184 * random.NextDouble(), z = -18 + 66 * random.NextDouble(), turn = random.NextDouble() * Tau;
            if (!passage.Floor(x, z, out double a, out _) || !passage.Floor(x + .01 * Cos(turn), z + .01 * Sin(turn), out double b, out _)) continue;
            inside++;
            step = Max(step, Abs(a - b));
            var normal = passage.Normal(x, z);
            grade = Max(grade, 1 - normal.Y);
        }
        double mouth = 0;
        foreach (int end in (ReadOnlySpan<int>)[0, 1])
        {
            // Across the bore at a centimetre from its end.
            double x0 = -90 + 178 * end, x1 = x0 + 2, z0 = 12 * Sin((x0 + 90) / 180 * 7), z1 = 12 * Sin((x1 + 90) / 180 * 7), long_ = Sqrt(4 + (z1 - z0) * (z1 - z0));
            double ax = 2 / long_, az = (z1 - z0) / long_, x = end == 0 ? x0 + .01 * ax : x1 - .01 * ax, z = end == 0 ? z0 + .01 * az : z1 - .01 * az;
            for (double side = -3.9; side <= 3.9; side += .1)
                mouth = Max(mouth, passage.Floor(x - az * side, z + ax * side, out double floor, out _) ? Abs(floor - Hill(x - az * side, z + ax * side)) : 9);
        }
        return new() { ["inside"] = inside, ["step"] = step, ["mouth"] = mouth, ["lean"] = grade };
    }

    /// <summary>Whether the ground for a height is the hill or the floor.</summary>
    public Report Choice()
    {
        Passage a = Tunnel(), b = Tunnel();
        var random = new Random(7);
        int wrong = 0, differ = 0, points = 0;
        for (int i = 0; i < 200000; i++)
        {
            double x = -80 + 160 * random.NextDouble(), z = -14 + 60 * random.NextDouble(), hill = Hill(x, z);
            if (!a.Floor(x, z, out double floor, out double high)) continue;
            bool open = a.Open(x, z, out double lid);
            // The hill has to cover a roof that is not cut free.
            if (!open && hill < floor + high + .8) continue;
            points++;
            double top = lid > 0 ? floor + lid : hill;
            // On the floor, under the roof, and on whatever lies above.
            if (a.Ground(x, floor - .3, z, hill) != floor || a.Ground(x, floor + high * .8, z, hill) != floor) wrong++;
            if (a.Ground(x, top + .2, z, hill) != (open && lid <= 0 ? floor : top)) wrong++;
            double y = floor + 30 * random.NextDouble();
            if (a.Ground(x, y, z, hill) != b.Ground(x, y, z, hill)) differ++;
        }
        double deck = a.Foot(-140, 80), below = Hill(-140, 80);
        bool bridge = a.Ground(-140, deck + .1, 80, below) == deck && a.Ground(-140, below + .5, 80, below) == below && deck > below + 4;
        return new() { ["points"] = points, ["wrong"] = wrong, ["differ"] = differ, ["bridge"] = bridge, ["beside"] = a.Ground(0, 0, 200, 7) == 7 };
    }

    /// <summary>Throw capsules at walls and roof and push them back.</summary>
    public Report Walls()
    {
        var passage = Tunnel();
        var random = new Random(11);
        int hits = 0, stuck = 0, bad = 0;
        double worst = 0;
        long bytes = GC.GetAllocatedBytesForCurrentThread();
        var watch = System.Diagnostics.Stopwatch.StartNew();
        const int count = 100000;
        for (int i = 0; i < count; i++)
        {
            double x = -70 + 140 * random.NextDouble(), z = -14 + 50 * random.NextDouble();
            if (!passage.Floor(x, z, out double floor, out double high)) continue;
            var p = new Vector3((float)x, (float)(floor + .6 + (high - .6) * random.NextDouble()), (float)z);
            var axis = Vector3.Forward.Rotated(Vector3.Up, (float)(random.NextDouble() * Tau));
            const float radius = .45f, reach = .9f;
            for (int k = 0; k < 24; k++)
            {
                Vector4 hit = default;
                float lever = float.NaN;
                passage.Contact(p, axis, radius, reach, Hill(p.X, p.Z), ref hit, ref lever);
                if (hit.W <= 0) break;
                if (k == 0) hits++;
                var normal = new Vector3(hit.X, hit.Y, hit.Z);
                if (!normal.IsFinite() || Abs(normal.Length() - 1) > 1e-3 || Abs(lever) > reach) bad++;
                p += normal * hit.W;
                if (k == 23 && hit.W > .03f)
                {
                    stuck++;
                    worst = Max(worst, hit.W);
                }
            }
        }
        double micros = watch.Elapsed.TotalMicroseconds / count;
        return new() { ["hits"] = hits, ["stuck"] = stuck, ["worst"] = worst, ["bad"] = bad, ["bytes"] = GC.GetAllocatedBytesForCurrentThread() - bytes, ["micros"] = micros };
    }

    /// <summary>The way from the road into the side bore stays clear, and a camera
    /// stays in the bore.</summary>
    public Report Ways()
    {
        var passage = Tunnel();
        double least = 9;
        double x0 = 0, z0 = 12 * Sin(3.5);
        for (double t = 0; t < .95; t += .01)
        {
            double x = x0 + 6 * t, z = z0 + 40 * t;
            passage.Floor(x, z, out double floor, out _);
            least = Min(least, passage.Room(new((float)x, (float)floor + 1, (float)z), out _));
        }
        passage.Floor(x0, z0, out double y, out _);
        var eye = new Vector3((float)x0, (float)y + 1, (float)z0);
        double hill = Hill(x0, z0);
        // Into the wall, up into the rock, along the bore, and above ground.
        float wall = passage.Sight(eye, eye + new Vector3(2, 0, -12), .3f, hill), roof = passage.Sight(eye, eye + Vector3.Up * 12, .3f, hill);
        float along = passage.Sight(eye, eye + new Vector3(4, .5f, 1.0f), .3f, hill), above = passage.Sight(eye + Vector3.Up * 40, eye, .3f, hill);
        passage.Floor(-140, 80, out double plank, out _);
        eye = new(-140, (float)plank + 1, 80);
        float deck = passage.Sight(eye, eye + new Vector3(-4, 1, .5f), .3f, Hill(-140, 80));
        return new() { ["deck"] = deck, ["least"] = least, ["wall"] = wall * 12.17f, ["roof"] = roof * 12, ["along"] = along, ["above"] = above };
    }

    /// <summary>Capsules around boxes, posts and balls.</summary>
    public Report Solids()
    {
        var solids = new LandmarkSolids();
        var random = new Random(3);
        float Any(float a, float b) => a + (b - a) * random.NextSingle();
        for (int i = 0; i < 400; i++)
        {
            var half = i % 3 == 0 ? new Vector3(Any(.1f, 3), Any(.1f, 2), Any(.1f, .5f)) : i % 3 == 1 ? new Vector3(0, 0, Any(.3f, 4)) : Vector3.Zero;
            var turn = new Basis(new Vector3(Any(-1, 1), Any(-1, 1), Any(-1, 1)).Normalized(), Any(0, 6));
            solids.Add(new("", LandmarkModel.Seat.Rigid, new(Any(-60, 60), Any(0, 4), Any(-60, 60)), turn, half, Any(.05f, .8f)), Transform3D.Identity);
        }
        solids.Settle();
        int hits = 0, bad = 0, missed = 0;
        double worst = 0;
        long bytes = GC.GetAllocatedBytesForCurrentThread();
        for (int i = 0; i < 60000; i++)
        {
            var p = new Vector3(Any(-62, 62), Any(0, 4), Any(-62, 62));
            var axis = Vector3.Forward.Rotated(Vector3.Up, Any(0, 6.3f)).Rotated(Vector3.Right, Any(-.5f, .5f));
            const float radius = .45f, reach = .9f;
            Vector4 hit = default;
            float lever = 0;
            solids.Contact(p, axis, radius, reach, ref hit, ref lever);
            // The same by brute force along the segment.
            float deep = 0;
            bool core = false;
            for (int b = 0; b < solids.Blocks.Count; b++)
            {
                var block = solids.Blocks[b];
                if (p.DistanceSquaredTo(block.At) > 100) continue;
                for (int k = -30; k <= 30; k++)
                {
                    var q = (p + axis * (reach * k / 30) - block.At) * block.Turn;
                    float gap = (q - q.Clamp(-block.Half, block.Half)).Length();
                    core |= gap < .02f;
                    deep = Max(deep, radius + block.Radius - gap);
                }
            }
            if (hit.W > 0) hits++;
            if (hit.W > 0 && Abs(new Vector3(hit.X, hit.Y, hit.Z).Length() - 1) > 1e-3) bad++;
            if ((hit.W > 0) != (deep > 0) && Abs(deep - hit.W) > .01) missed++;
            if (!core) worst = Max(worst, Abs(deep - hit.W));
        }
        return new() { ["hits"] = hits, ["bad"] = bad, ["missed"] = missed, ["worst"] = worst, ["bytes"] = GC.GetAllocatedBytesForCurrentThread() - bytes };
    }

    /// <summary>Whether the island has been baked here.</summary>
    public bool Island() => Godot.FileAccess.FileExists("res://assets/island/height.bin");

    private static double Ground(double x, double z) => Simulation.Terrain.Island.Height(x, z);

    /// <summary>The corner of the openings that the walls of each landmark know, less the
    /// corner of its own tunnels.</summary>
    public Vector2[] Openings(Node parent)
    {
        var landmarks = new Landmarks();
        parent.AddChild(landmarks);
        List<Vector2> off = [];
        foreach (var name in Tunnels)
        {
            var site = Landmarks.Sites.First(entry => entry.Model == name);
            var model = new LandmarkModel(name);
            var passage = Landmarks.Dig(model, Landmarks.Pose(site.At, site.Yaw, Ground), Ground);
            landmarks.Raise(site, model, Ground, Landmarks.Soil, passage);
            if (passage.Holes.Length == 0) continue;
            var walls = landmarks.GetChild(-1).GetChildren().OfType<MeshInstance3D>().Select(part => (ShaderMaterial)part.MaterialOverride)
                .First(paint => paint.Shader.ResourcePath.EndsWith("relic.gdshader"));
            var frame = walls.GetShaderParameter("hole_frame").AsVector4();
            off.Add(new Vector2(frame.X, frame.Y) - passage.Bounds.Grow(1).Position);
        }
        landmarks.Free();
        return [.. off];
    }

    public string[] Tunnels => [.. Landmarks.Sites.Where(site => new LandmarkModel(site.Model).Bores.Length > 0).Select(site => site.Model)];

    /// <summary>One landmark with tunnels on the island: the rock over its roofs, the
    /// steepest floor, and the gap between the drawn floor and the one a wheel meets.</summary>
    public Report Site(string name)
    {
        var site = Landmarks.Sites.First(entry => entry.Model == name);
        var model = new LandmarkModel(name);
        var anchor = new Transform3D(new Basis(Vector3.Up, site.Yaw), new(site.At.X, (float)Ground(site.At.X, site.At.Y), site.At.Y));
        var passage = Landmarks.Dig(model, anchor, Ground);
        double cover = 99, grade = 0, tilt = 0, drawn = 0, sill = 0;
        Vector2 bare = default, steep = default, banked = default;
        foreach (var bore in model.Bores)
        {
            var line = bore.Line;
            for (int i = 0; i < line.Length - 1; i++)
            {
                double dx = line[i + 1].X - line[i].X, dz = line[i + 1].Z - line[i].Z, long_ = Sqrt(dx * dx + dz * dz);
                double beside = double.NaN;
                for (int k = -4; k <= 4; k++)
                {
                    double off = k / 4.0 * (line[i].Half - .1);
                    var p = anchor * new Vector3((float)(line[i].X + dx * .5 - dz / long_ * off), 0, (float)(line[i].Z + dz * .5 + dx / long_ * off));
                    if (!passage.Floor(p.X, p.Z, out double floor, out double high)) continue;
                    var ahead = anchor.Basis * new Vector3((float)(dx / long_), 0, (float)(dz / long_));
                    // NaN beside a place without a floor compares as false.
                    if (Abs(floor - beside) / (line[i].Half * .25) > tilt) (tilt, banked) = (Abs(floor - beside) / (line[i].Half * .25), new((float)line[i].X, (float)line[i].Z));
                    beside = floor;
                    // The first metres follow the hill as it is.
                    bool own = (i > 1 || bore.First != Passage.End.Hill) && (i < line.Length - 3 || bore.Last != Passage.End.Hill);
                    // Decks are ridden in suites of their own, some of them only downhill.
                    if (k == 0 && own && bore.First != Passage.End.Fixed && passage.Floor(p.X + 3 * ahead.X, p.Z + 3 * ahead.Z, out double next, out _) && Abs(next - floor) / 3 > grade)
                        (grade, steep) = (Abs(next - floor) / 3, new((float)line[i].X, (float)line[i].Z));
                    // Nothing lies over a deck.
                    if (line[i].High <= 0 || passage.Open(p.X, p.Z, out double lid)) continue;
                    double over = Ground(p.X, p.Z) - floor - high;
                    // In front of a mouth the hill itself is the floor.
                    if (over < .6 - high) continue;
                    if (over < cover) (cover, bare) = (over, new((float)(line[i].X + dx * .5), (float)(line[i].Z + dz * .5)));
                }
            }
        }
        // Where the drawn hill ends, the floor has to be level with it.
        foreach (var bore in model.Bores)
            foreach (var (end, last) in ((Passage.Station, Passage.End)[])[(bore.Line[0], bore.First), (bore.Line[^1], bore.Last)])
                if (last == Passage.End.Hill)
                {
                    var p = anchor * new Vector3((float)end.X, 0, (float)end.Z);
                    sill = Max(sill, Abs(passage.Bed(p.X, p.Z) - Ground(p.X, p.Z)));
                }
        int count = 0;
        Vector3 apart = default;
        foreach (var part in model.Parts.Values)
        {
            bool deck = part.Name.StartsWith("deck", StringComparison.Ordinal);
            if (!deck && !part.Name.Contains("floor")) continue;
            for (int i = 0; i < part.Points.Length; i++)
            {
                var p = anchor * part.Points[i];
                if (!passage.Floor(p.X, p.Z, out double floor, out _)) continue;
                double top = !deck ? passage.Bed(p.X, p.Z) : part.Seat == LandmarkModel.Seat.Rigid ? p.Y : passage.Foot(p.X, p.Z) + part.Points[i].Y;
                // Only the top of a plank carries a wheel. Tin and beams may lie below it.
                if (deck && top < floor - .02) continue;
                count++;
                if (Abs(top - floor) > drawn) (drawn, apart) = (Abs(top - floor), part.Points[i]);
            }
        }
        return new() { ["cover"] = cover, ["bare"] = bare, ["grade"] = grade, ["steep"] = steep, ["tilt"] = tilt, ["banked"] = banked, ["drawn"] = drawn, ["apart"] = apart, ["points"] = count, ["sill"] = sill, ["bores"] = model.Bores.Length };
    }

    /// <summary>How many places around a rider in each tunnel put the camera of a replay
    /// outside of it.</summary>
    public int Thrown(string name)
    {
        using var sand = new Sand();
        int thrown = 0;
        foreach (string bore in Bores(name))
            foreach (var at in Way(name, Array.IndexOf(Bores(name), bore), 0, false))
            {
                if (Groundwork.Passage(at.X, at.Y) is not { } passage || !passage.Floor(at.X, at.Y, out double floor, out double high) || high <= 0) continue;
                if (Groundwork.Open(at.X, at.Y, 8) || Ground(at.X, at.Y) < floor + high) continue;
                var center = new Vector3(at.X, (float)floor + .8f, at.Y);
                for (int turn = 0; turn < 8; turn++)
                {
                    var boom = new Camera.Boom();
                    var eye = boom.Stand(sand.soil, center, center + new Vector3((float)Sin(turn * PI / 4), .26f, (float)Cos(turn * PI / 4)) * 6.6f, .28, 0, 0, false);
                    // A mouth leads out into the open.
                    if (!sand.soil.Under(eye.X, eye.Z, eye.Y) && passage.Floor(eye.X, eye.Z, out _, out _) || eye.Y > floor + high + 3) thrown++;
                }
            }
        return thrown;
    }

    /// <summary>The way through a bore of the island, with a run-up outside each open
    /// end. Side is the share of its half width that the way keeps to the right.</summary>
    public Vector2[] Way(string name, int bore, double side, bool back)
    {
        var site = Landmarks.Sites.First(entry => entry.Model == name);
        var anchor = Landmarks.Pose(site.At, site.Yaw, Ground);
        var plan = new LandmarkModel(name).Bores[bore];
        var way = new List<Vector2>();
        for (int i = 0; i < plan.Line.Length; i++)
        {
            Passage.Station here = plan.Line[i], a = plan.Line[Max(0, i - 1)], b = plan.Line[Min(plan.Line.Length - 1, i + 1)];
            var along = new Vector2((float)(b.X - a.X), (float)(b.Z - a.Z)).Normalized();
            var at = new Vector2((float)here.X, (float)here.Z) + new Vector2(-along.Y, along.X) * (float)(side * here.Half);
            if (i == 0 && plan.First == Passage.End.Hill) way.Add(at - along * 9);
            way.Add(at);
            if (i == plan.Line.Length - 1 && plan.Last == Passage.End.Hill) way.Add(at + along * 9);
        }
        // A machine cannot stand on the very tip of a jetty.
        if (plan.Last == Passage.End.Level) way.RemoveRange(way.Count - 2, 2);
        if (back) way.Reverse();
        // A side room is reached along the road before it. Its guns fill the far half.
        if (plan.First == Passage.End.Joined)
        {
            way.RemoveRange(way.Count / 2, way.Count - way.Count / 2);
            var road = new LandmarkModel(name).Bores[0].Line.Select(at => new Vector2((float)at.X, (float)at.Z)).ToArray();
            int turn = Enumerable.Range(0, road.Length).MinBy(i => road[i].DistanceTo(way[0]));
            way.InsertRange(0, road[Max(0, turn - 12)..Max(1, turn - 2)]);
        }
        Vector2[] line = [.. way.Select(p => anchor * new Vector3(p.X, 0, p.Y)).Select(p => new Vector2(p.X, p.Z))];
        if ((back ? plan.Last : plan.First) == Passage.End.Hill) line[0] = RunUp(line[0], line[1]);
        return line;
    }

    /// <summary>Where a machine comes from that rides into a mouth. On loose ground none holds
    /// on to a bank that falls off sideways by more than one in two. Where the ground straight
    /// before the mouth does, it comes from further off, by the least turn that leaves it grip to drive.</summary>
    private static Vector2 RunUp(Vector2 start, Vector2 mouth)
    {
        double Tilt(Vector2 way)
        {
            var side = way.Orthogonal().Normalized();
            return Abs(Enumerable.Range(0, 12).Select(i => mouth + way * ((i + .5f) / 12))
                .Average(p => Ground(p.X + side.X, p.Y + side.Y) - Ground(p.X - side.X, p.Y - side.Y))) / 2;
        }
        if (Tilt(start - mouth) < .5) return start;
        var far = (start - mouth).Normalized() * 24;
        return mouth + Enumerable.Range(1, 12).Select(i => far.Rotated(Mathf.DegToRad((i + 1) / 2 * (i % 2 == 0 ? 10 : -10)))).First(way => Tilt(way) < .35);
    }

    /// <summary>A point beside a landmark, this far above its ground or its tunnel floor.</summary>
    public Vector3 Point(string name, double x, double z, double rise, bool under)
    {
        var site = Landmarks.Sites.First(entry => entry.Model == name);
        var p = Landmarks.Pose(site.At, site.Yaw, Groundwork.Ground) * new Vector3((float)x, 0, (float)z);
        double ground = under && Groundwork.Passage(p.X, p.Z) is { } passage ? passage.Bed(p.X, p.Z) : Max(Groundwork.Ground(p.X, p.Z), 0);
        return p with { Y = (float)(ground + rise) };
    }

    /// <summary>The floor of the tunnel under a place.</summary>
    public double Bed(Vector2 at) => Groundwork.Passage(at.X, at.Y)?.Bed(at.X, at.Y) ?? double.NaN;

    /// <summary>Whether the first rider of a running game has a roof above.</summary>
    public bool Inside(RideGame game) => game.riders[0].As<Machine>() is var m && m.Roofed;

    /// <summary>Hang all loose pieces around a point of a running game.</summary>
    public void Hang(Node game, Vector3 at)
    {
        foreach (var node in game.FindChildren("strewn", "", true, false)) ((Strewn)node).Look([at]);
    }

    /// <summary>Whether a way through a bore begins below the hill. A deck lies above its ground.</summary>
    public bool Deep(string name, int bore, bool back) => new LandmarkModel(name).Bores[bore] is var plan && (back ? plan.Last : plan.First) != Passage.End.Hill && plan.Line[0].High > 0;

    /// <summary>The ways through a landmark. Decks in mid-air are ridden in suites of their own.</summary>
    public string[] Bores(string name) => [.. new LandmarkModel(name).Bores.Where(bore => bore.First != Passage.End.Fixed).Select(bore => bore.Name)];

    /// <summary>Pieces that stand on ground which a tunnel has cut away.</summary>
    public int Floating => Groundwork.Sites.Where(site => site.Passage != null).Sum(site => site.Model.Places.Count(place =>
    {
        var p = Landmarks.Pose(site.Site.At, site.Site.Yaw, Ground) * new Vector3(place.At.X, 0, place.At.Y);
        return site.Model.Parts[place.Part].Seat != LandmarkModel.Seat.Lined && Array.Exists(site.Passage!.Holes, hole => hole.Edge(p.X, p.Z) < 0);
    }));

    /// <summary>Triangles of all models and levels that name a vertex which is not there.</summary>
    public int Torn => Landmarks.Sites.Select(site => site.Model).Append("nature").Sum(name => new LandmarkModel(name).Parts.Values.Sum(part =>
        part.Levels.Select(level => level.Corners).Append(part.Corners).Sum(corners => corners.Length == 0 ? 1 : corners.Count(i => i < 0 || i >= part.Points.Length))));

    /// <summary>Every solid stands near the drawn part it belongs to and at a finite place.</summary>
    public Report Standing(string name)
    {
        var site = Landmarks.Sites.First(entry => entry.Model == name);
        var model = new LandmarkModel(name);
        var anchor = new Transform3D(new Basis(Vector3.Up, site.Yaw), new(site.At.X, (float)Ground(site.At.X, site.At.Y), site.At.Y));
        var passage = model.Bores.Length == 0 ? null : Landmarks.Dig(model, anchor, Ground);
        int count = 0, lost = 0;
        double far = 0;
        foreach (var (solid, pose) in Landmarks.Poses(model, anchor, Ground, passage))
        {
            count++;
            var p = pose * solid.At;
            if (!p.IsFinite()) lost++;
            // The nearest vertex of the model as it was made.
            double near = 99;
            foreach (var part in model.Parts.Values)
                if (part.Name.StartsWith(solid.Part, StringComparison.Ordinal))
                    foreach (var point in part.Points)
                    {
                        var q = (point - solid.At) * solid.Turn;
                        near = Min(near, (q - q.Clamp(-solid.Half, solid.Half)).Length() - solid.Radius);
                    }
            far = Max(far, near);
        }
        return new() { ["count"] = count, ["lost"] = lost, ["far"] = far };
    }

    /// <summary>The view from behind on a bike that stands on every free spot around a
    /// landmark, and then on one that rides past it. Hidden counts views with a wall
    /// before the rider, lost those from inside of one or without a direction, and leap is
    /// the farthest that the camera moves against the bike within a tick.</summary>
    public Report Watch(Node parent, string name)
    {
        var site = Landmarks.Sites.First(entry => entry.Model == name);
        using var sand = new Sand();
        using var bike = Machine.Create(sand);
        var camera = new Camera.ChaseCamera { slot_aspect = 1.7778 };
        parent.AddChild(camera);
        var walls = Groundwork.Solids.Blocks.Where(block => new Vector2(block.At.X, block.At.Z).DistanceTo(site.At) < 70
            && new[] { block.Half.X, block.Half.Y, block.Half.Z }.Order().ElementAt(1) + block.Radius > .35f).ToArray();
        var close = walls;
        bool Blocked(Vector3 p, float reach) => Array.Exists(close, block =>
        {
            var q = (p - block.At) * block.Turn;
            float limit = Max(.02f, block.Radius + reach);
            return q.DistanceSquaredTo(q.Clamp(-block.Half, block.Half)) < limit * limit;
        });
        int views = 0, hidden = 0, lost = 0;
        double leap = 0;
        Vector3 where = default, sprung = default;
        bool Place(Vector2 at, double yaw)
        {
            double y = sand.soil.Height(at.X, at.Y);
            var body = bike.physics;
            close = Array.FindAll(walls, block => new Vector2(block.At.X, block.At.Z).DistanceTo(at) < block.Reach + 9);
            if (Blocked(new(at.X, (float)y + .8f, at.Y), .6f) || Groundwork.Open(at.X, at.Y, 3) || y < .3) return false;
            body.Position = new(at.X, (float)y + .62f, at.Y);
            body.Orientation = new(Vector3.Up, (float)yaw);
            return true;
        }
        void Look(double dt)
        {
            camera.Follow(bike.physics, sand.soil, dt, Vector2.Zero, false, null, null);
            views++;
            Vector3 rider = bike.physics.Position + Vector3.Up * .3f, eye = camera.Position;
            if (Enumerable.Range(0, 60).Any(i => Blocked(rider.Lerp(eye, i / 60f), -.02f))) (hidden, where) = (hidden + 1, rider);
            if (Blocked(eye, 0) || eye.DistanceTo(rider) < .5f) lost++;
        }
        bike.spawn(site.At);
        bike.physics.Grounded = true;
        for (int z = -44; z <= 44; z += 4)
            for (int x = -44; x <= 44; x += 4)
                for (int turn = 0; turn < 4; turn++)
                {
                    bike.physics.Velocity = default;
                    if (!Place(site.At + new Vector2(x, z), turn * PI / 2)) break;
                    camera.initialized = false;
                    Look(1 / 120.0);
                }
        var standing = (views, hidden, lost);
        (views, hidden, lost) = (0, 0, 0);
        for (int pass = 0; pass < 24; pass++)
        {
            double yaw = pass * PI / 12;
            var along = new Vector2((float)Sin(yaw), (float)Cos(yaw));
            var from = site.At + new Vector2(along.Y, -along.X) * (pass * 7 % 41 - 20) - along * 45;
            camera.initialized = false;
            bike.physics.Velocity = new Vector3(along.X, 0, along.Y) * 14;
            Vector3 last = default;
            for (int tick = 0; tick < 770; tick++)
            {
                float stood = bike.physics.Position.Y;
                if (!Place(from + along * (tick * 14 / 120f), yaw)) { camera.initialized = false; continue; }
                // Nobody rides up or down a wall in one step.
                if (Abs(bike.physics.Position.Y - stood) > .6) camera.initialized = false;
                bool fresh = !camera.initialized;
                Look(1 / 120.0);
                var arm = camera.Position - bike.physics.Position;
                // Over a cliff the ground lifts it. Only the way to the side counts.
                arm.Y = 0;
                if (!fresh && arm.DistanceTo(last) > leap) (leap, sprung) = (arm.DistanceTo(last), bike.physics.Position);
                last = arm;
            }
        }
        camera.QueueFree();
        return new() { ["views"] = standing.views, ["hidden"] = standing.hidden, ["lost"] = standing.lost, ["where"] = where, ["ticks"] = views, ["passed"] = hidden, ["leap"] = leap, ["sprung"] = sprung };
    }

    public string[] Models => [.. Landmarks.Sites.Select(site => site.Model)];
}
