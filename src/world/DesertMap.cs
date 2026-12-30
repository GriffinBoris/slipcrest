#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using Slipcrest.World;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Terrain;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class DesertMap : RefCounted
{
    public const int GROVE = 0;
    public const int NEEDLES = 1;
    public const int ARCH = 2;
    public const int CAMP = 3;
    public const int STEPPE = 4;
    public const int SCREE = 5;
    public const double CELL = 176.0;
    public const double RANGE = 510.0;
    public const double KEEP = 618.0;
    public const int SALT = 0x78af37;
    public static readonly GArray PREFIX = new GArray
    {
        "Saffron",
        "Fox",
        "Split",
        "Amber",
        "Painted",
        "Low",
        "Blue",
        "Wren",
        "Echo",
        "Moon",
        "Dust",
        "Shale",
        "Long",
        "Copper",
        "Sun",
        "White",
        "High",
        "Tamarisk"
    };
    public static readonly GArray SUFFIX = new GArray
    {
        new GArray { "Spring", "Grove", "Hollow" },
        new GArray { "Needles", "Crown", "Bluffs" },
        new GArray { "Arch", "Gate", "Window" },
        new GArray { "Station", "Outpost", "Camp" },
        new GArray { "Wash", "Basin", "Vale" },
        new GArray { "Breaks", "Shelf", "Stones" }
    };
    public GArray anchors = new GArray();
    public GDict active = new GDict();
    public GArray centers = new GArray();
    public int world_seed = -1;
    public int revision = 0;
    public WorldContacts obstacles = new WorldContacts();
    internal readonly Trailside Trails = new();
    public FastNoiseLite regional = new FastNoiseLite();

    public DesertMap()
    {
        obstacles.District(District.GARAGE, District.MINE, District.SHOPS.Select(item => item.AsVector2()).ToArray(), District.CRUSHERS.Select(item => item.AsVector2()).ToArray());
    }

    public void reset(Sand terrain, Vector2 wild)
    {
        active.Clear();
        obstacles.Clear();
        centers.Clear();
        Trails.Reset();
        anchors = Machine.SITES + new GArray { wild } + Parks.SITES;
        if (!terrain.field.Flooded) anchors.RemoveAt(Machine.SITES.Count + 1 + Parks.WASH);
        world_seed = terrain.world_seed;
        regional.Seed = world_seed ^ SALT;
        regional.NoiseType = FastNoiseLite.NoiseTypeEnum.SimplexSmooth;
        regional.Frequency = .00083f;
        regional.FractalOctaves = 3;
    }

    public RandomNumberGenerator _stream(Vector2I key)
    {
        RandomNumberGenerator random = new RandomNumberGenerator();
        random.Seed = (ulong)((key.X * 73856093) ^ (key.Y * 19349663) ^ (world_seed * 83492791) ^ SALT);
        return random;
    }

    public static double distance_sq(Vector2 p, GArray eyes)
    {
        double d = double.PositiveInfinity;
        for (int i = 0; i < eyes.Count; i++)
        {
            Vector2 eye = eyes[i].AsVector2();
            d = Math.Min(d, eye.DistanceSquaredTo(p));
        }
        return d;
    }

    public bool @protected(Vector2 p)
    {
        if (Math.Abs(p.X - 149.0) < 90.0 && Math.Abs(p.Y + 123.0) < 168.0)
        {
            return true;
        }
        if (p.DistanceSquaredTo(District.GARAGE) < 10000.0 || p.DistanceSquaredTo(District.MINE) < 10000.0)
        {
            return true;
        }
        Vector2 park = p - District.PARK;
        if (Math.Abs(park.X) < 54.0 && park.Y > -80.0 && park.Y < 475.0)
        {
            return true;
        }
        foreach (Variant aValue in anchors)
        {
            Vector2 a = aValue.AsVector2();
            Vector2 local = p - a;
            if (local.LengthSquared() < 118.0 * 118.0 || (Math.Abs(local.X) < 39.0 && local.Y > 0.0 && local.Y < 180.0))
            {
                return true;
            }
        }
        // Keep the marked drag strip, tow approach and start of the sprint clear.
        if (Math.Abs(p.X) < 54.0 && p.Y is > -140 and < 954)
        {
            return true;
        }
        return OnCourse(p);
    }

    // The timing strip, its braking area and the run-out below every park
    // start. Scenery belonging to those places has to stay off them as well.
    private static bool OnCourse(Vector2 p)
    {
        Vector2 strip = p - Parks.SITES[5].AsVector2();
        if (Math.Abs(strip.X) < 64 && strip.Y is > -80 and < 1290) return true;
        foreach (Variant start in Parks.SITES)
        {
            Vector2 local = p - start.AsVector2();
            if (Math.Abs(local.X) < 26 && local.Y is > -18 and < 345) return true;
        }
        return false;
    }

    // An arch or a spire stands on several metres of rock. Measure the ground
    // under all of it, not only below the middle.
    private static (double Low, double Relief) Footing(Sand terrain, string kind, Vector2 p, double yaw, double size)
    {
        double low = double.PositiveInfinity, high = double.NegativeInfinity;
        var along = new Vector2((float)Math.Cos(yaw), -(float)Math.Sin(yaw));
        Span<Vector2> feet = kind == "arch"
            ? [along * 12, along * 22, along * -12, along * -22, along.Orthogonal() * 4]
            : [new(5, 0), new(-5, 0), new(0, 5), new(0, -5), Vector2.Zero];
        foreach (var foot in feet)
        {
            var at = p + foot * (float)size;
            double y = terrain.@base(at.X, at.Y);
            low = Math.Min(low, y);
            high = Math.Max(high, y);
        }
        return (low, high - low);
    }

    // Turn and move a natural arch until both legs meet similar ground.
    private bool Seat(DesertSite site, Sand terrain, string kind, ref Vector2 p, ref double yaw, double size, float reach)
    {
        double best = double.PositiveInfinity, turn = yaw;
        var spot = p;
        for (int i = 0; i < 24; i++)
        {
            var q = p + Vector2.FromAngle(2.4f * i) * Mathf.Sqrt(i) * 9;
            if (OnCourse(q) || site.key.Y != -1000000 && @protected(q) || !SundialTrail.Clear(q, reach)) continue;
            for (int j = 0; j < (kind == "arch" ? 6 : 1); j++)
            {
                double a = yaw + j * Math.PI / 6;
                double cost = Footing(terrain, kind, q, a, size).Relief + .05 * i + .1 * j;
                if (cost >= best) continue;
                (best, spot, turn) = (cost, q, a);
            }
        }
        if (best > (kind == "arch" ? 7 : 5)) return false;
        (p, yaw) = (spot, turn);
        return true;
    }

    public DesertSite locate(Vector2I key, Sand terrain)
    {
        RandomNumberGenerator rng = _stream(key);
        DesertSite site = new DesertSite();
        site.key = key;
        site.seed_id = (int)rng.Randi();
        site.yaw = rng.RandfRange((float)(-Math.PI), (float)Math.PI);
        if (key.Y == -1000000)
        {
            int index = key.X;
            Vector2 start = anchors[index].AsVector2();
            double side = index % 2 == 0 ? -1.0 : 1.0;
            site.center = start + new Vector2((float)(side * rng.RandfRange(42.0f, 58.0f)), rng.RandfRange(71.0f, 98.0f));
            site.style = new GArray { ARCH, STEPPE, NEEDLES, GROVE, NEEDLES, CAMP, ARCH, SCREE, NEEDLES, STEPPE, ARCH, GROVE, SCREE, GROVE }[index].AsInt32();
            if (index == Machine.SITES.Count + 1 + Parks.WASH) site.center = start + new Vector2(-106, 73);
            if (index == Machine.SITES.Count + 1 + 5) site.center = start + new Vector2(-104, 86);
            site.yaw = side * .48;
            if (index == 0)
            {
                // Move the window along the grade for each seed. The
                // pillars always straddle the approach from Launch Valley.
                var gate = SundialTrail.All[0];
                float station = 53 + .55f * (site.center.Y - 84);
                site.center = gate.At(station);
                var forward = gate.Forward(station);
                site.yaw = Mathf.Atan2(forward.X, forward.Y);
            }
            site.wildlife = new GArray { 0, 1, 3, 5, 6, 9, 11 }.Contains(index) ? 2 : 1;
            site.balloon = new GArray { 0, 3, 5, 6, 9 }.Contains(index);
            site.whirlwind = new GArray { 0, 1, 2, 4, 7, 8, 10, 12 }.Contains(index);
        }
        else
        {
            Vector2 center = ((Vector2)key + new Vector2(.5f, .5f)) * (float)CELL;
            site.center = center + new Vector2(rng.RandfRange(-.36f, .36f), rng.RandfRange(-.36f, .36f)) * (float)CELL;
            if (site.center.Y < -1850 || @protected(site.center))
            {
                return null;
            }
            Vector2 p = site.center;
            double h = terrain.@base(p.X, p.Y);
            double relief = Math.Abs(terrain.@base(p.X + 8.0, p.Y) - terrain.@base(p.X - 8.0, p.Y)) + Math.Abs(terrain.@base(p.X, p.Y + 8.0) - terrain.@base(p.X, p.Y - 8.0));
            double moisture = regional.GetNoise2Dv(p) - Math.Clamp((h - 26.0) * .006, -.21, .31);
            float chance = rng.Randf();
            if (relief > 6.0 || moisture < -.24)
            {
                site.style = chance < .22 ? NEEDLES : (chance < .29 ? ARCH : SCREE);
            }
            else if (chance < .09 && relief < 2.8)
            {
                site.style = CAMP;
            }
            else if (moisture > .16 && chance < .67)
            {
                site.style = chance < .31 ? GROVE : STEPPE;
            }
            else
            {
                site.style = chance < .14 ? ARCH : (chance < .5 ? STEPPE : SCREE);
            }
            site.wildlife = new GArray { GROVE, STEPPE, CAMP }.Contains(site.style) ? (rng.Randf() < .53 ? 2 : 1) : (rng.Randf() < .32 ? 1 : 0);
            site.balloon = rng.Randf() < .023;
            site.whirlwind = new GArray { SCREE, NEEDLES }.Contains(site.style) && rng.Randf() < .23;
        }
        site.title = PREFIX[rng.RandiRange(0, PREFIX.Count - 1)].AsString() + " " + SUFFIX[site.style].AsGodotArray()[rng.RandiRange(0, 2)].AsString();
        return site;
    }

    public void populate(DesertSite site, Sand terrain)
    {
        RandomNumberGenerator rng = new RandomNumberGenerator();
        rng.Seed = (ulong)site.seed_id;
        Vector2 p = site.center;
        if (site.style == ARCH)
        {
            _add(site, terrain, "arch", p, site.yaw, rng.RandfRange(.87f, 1.22f));
        }
        // Broken ground that cannot carry an arch still gets its towers.
        if (site.style == NEEDLES || site.style == ARCH && site.Landmarks.Count == 0)
        {
            for (int i = 0; i < rng.RandiRange(3, 6); i++)
            {
                Vector2 q = p + Vector2.FromAngle((float)(i * 2.4)) * (float)Math.Sqrt(i) * rng.RandfRange(6.0f, 13.0f);
                _add(site, terrain, "spire", q, rng.RandfRange((float)(-Math.PI), (float)Math.PI), rng.RandfRange(.56f, 1.44f));
            }
        }
        if (site.style == CAMP)
        {
            for (int i = 0; i < rng.RandiRange(1, 3); i++)
            {
                Vector2 q = p + new Vector2((float)(i * 10.0), rng.RandfRange(-1.0f, 1.0f)).Rotated((float)(-site.yaw));
                // Neighbours open toward each other.
                _add(site, terrain, i % 2 == 0 ? "tent" : "shelter", q, site.yaw + (i % 2 == 0 ? Math.PI : 0), 1.0);
            }
            _add(site, terrain, "mast", p + new Vector2(-6.0f, 2.0f), site.yaw, 1.0);
            _add(site, terrain, "lamp", p + new Vector2(-6.0f, 2.0f), site.yaw, 1.0);
        }
        else if (site.style == GROVE || site.style == STEPPE)
        {
            int count = site.style == GROVE ? rng.RandiRange(5, 11) : rng.RandiRange(2, 5);
            for (int i = 0; i < count; i++)
            {
                Vector2 q = p + Vector2.FromAngle((float)(rng.Randf() * Math.Tau)) * (float)Math.Sqrt(i) * (float)(site.style == GROVE ? 6.0 : 11.0);
                bool palm = site.style == GROVE && rng.Randf() < .68;
                _add(site, terrain, palm ? "palm" : "tree", q, rng.Randf() * Math.Tau, rng.RandfRange(.68f, 1.32f));
            }
        }
        for (int i = 0; i < rng.RandiRange(4, 12); i++)
        {
            Vector2 q = p + Vector2.FromAngle((float)(rng.Randf() * Math.Tau)) * rng.RandfRange(10.0f, 34.0f);
            if (site.style == ARCH && Math.Abs((q - p).Rotated((float)site.yaw).X) < 10.0)
            {
                continue;
            }
            bool green = new GArray { GROVE, CAMP, STEPPE }.Contains(site.style) && rng.Randf() < .82;
            _add(site, terrain, green ? "bush" : "stone", q, rng.Randf() * Math.Tau, rng.RandfRange(.43f, 1.61f));
        }
    }

    public void _add(DesertSite site, Sand terrain, string kind, Vector2 p, double yaw, double size)
    {
        if (site.key.Y != -1000000 && @protected(p))
        {
            return;
        }
        if (kind is not ("arch" or "spire") && OnCourse(p)) return;
        if (kind is "arch" or "spire")
        {
            // Outcrops extend past the 12 m raster clearance. Use the
            // full station geometry when placing these few large sites.
            bool gate = site.key == new Vector2I(0, -1000000) && kind == "arch";
            float reach = 6f + (kind == "arch" ? 27f : 7f) * (float)size;
            if (!gate && !Seat(site, terrain, kind, ref p, ref yaw, size, reach)) return;
        }
        else if (TerrainField.Trail(p.X, p.Y) < 7) return;
        if (terrain.haul != null)
        {
            if (terrain.haul.track(p.X, p.Y) > .16)
            {
                return;
            }
            if (Math.Abs(p.X - 149.0) < 80.0 && Math.Abs(p.Y + 123.0) < 157.0)
            {
                return;
            }
        }
        if (kind is "tree" or "palm" or "bush")
        {
            // Choose a nearby runoff pocket, not a point on the skyline.
            double best = double.PositiveInfinity;
            Vector2 foot = p;
            for (int j = 0; j < 5; j++)
            {
                Vector2 q = p + Vector2.FromAngle((float)(yaw + 2.4 * j)) * (float)Math.Sqrt(j) * 3.4f;
                if (TerrainField.Trail(q.X, q.Y) < 7 || terrain.haul != null && terrain.haul.track(q.X, q.Y) > .16)
                {
                    continue;
                }
                if (site.key.Y != -1000000 && @protected(q))
                {
                    continue;
                }
                double y = terrain.@base(q.X, q.Y);
                double uphill = terrain.@base(q.X + 3.0, q.Y - 8.0) - y;
                double cost = y - .52 * Math.Clamp(uphill, -2.0, 2.0) + .32 * j;
                if (cost < best)
                {
                    best = cost;
                    foot = q;
                }
            }
            p = foot;
            if (best > 60.0 && kind == "palm")
            {
                kind = "tree";
            }
        }
        double floor = kind is "arch" or "spire" ? Footing(terrain, kind, p, yaw, size).Low : terrain.@base(p.X, p.Y);
        Vector3 point = new Vector3(p.X, (float)floor, p.Y);
        Basis frame = new Basis(Vector3.Up, (float)yaw);
        if (kind is "tent" or "shelter" or "stone")
        {
            Vector3 normal = new Vector3((float)(terrain.@base(p.X - 3.0, p.Y) - terrain.@base(p.X + 3.0, p.Y)), 6.0f, (float)(terrain.@base(p.X, p.Y - 3.0) - terrain.@base(p.X, p.Y + 3.0))).Normalized();
            frame = new Basis(new Quaternion(Vector3.Up, normal)) * frame;
        }
        Transform3D pose = new Transform3D(frame.Scaled(Vector3.One * (float)size), point);
        site.Landmarks.Add((kind, pose));
        // Overlapping spheres follow the pillar profiles and arch crown. The
        // renderer and contact proxies share one placement, even without a GPU.
        if (kind == "arch")
        {
            foreach (double side in new double[] { -1.0, 1.0 })
            {
                for (int i = 0; i < 5; i++)
                {
                    sphere(site, pose, new Vector3((float)(side * (14.0 - .5 * i)), (float)(i * 4.0), 0.0f), 7.1 - i * .75, size);
                }
                sphere(site, pose, new Vector3((float)(side * 19.0), 3.0f, 1.0f), 6.1, size);
                sphere(site, pose, new Vector3((float)(side * 22.0), 1.0f, -1.0f), 4.8, size);
                sphere(site, pose, new Vector3((float)(side * 17.0), 9.0f, 1.0f), 4.3, size);
            }
            for (int i = 0; i < 9; i++)
            {
                double a = Math.PI * (i + 1) / 10.0;
                sphere(site, pose, new Vector3((float)(Math.Cos(a) * 12.0), (float)(Math.Sin(a) * 12.0 + 5.0), (float)(Math.Sin(a * 4.0) * .6)), 3.4, size);
            }
        }
        else if (kind == "spire")
        {
            for (int i = 0; i < 5; i++)
            {
                sphere(site, pose, new Vector3((float)(i * .25), (float)(i * 4.0), 0.0f), 6.0 - i * .56, size);
            }
            sphere(site, pose, new Vector3(-1.0f, 3.0f, 2.0f), 4.6, size);
        }
    }

    public void sphere(DesertSite site, Transform3D pose, Vector3 point, double radius, double scale)
    {
        Vector3 c = pose * point;
        Append(ref site.rocks, new Vector4(c.X, c.Y, c.Z, (float)(radius * scale)));
    }

    public bool refresh(Sand terrain, GArray eyes)
    {
        GArray next = new GArray();
        for (int i = 0; i < eyes.Count; i++)
        {
            Vector2 eye = eyes[i].AsVector2();
            next.Add((Vector2I)(eye / 51.0f).Floor());
        }
        if (next.RecursiveEqual(centers))
        {
            return false;
        }
        centers = next;
        foreach (Variant key in new GArray(active.Keys))
        {
            if (distance_sq(active[key].As<DesertSite>().center, eyes) > KEEP * KEEP)
            {
                active.Remove(key);
            }
        }
        GDict wanted = new GDict();
        for (int n = 0; n < anchors.Count; n++)
        {
            if (distance_sq(anchors[n].AsVector2(), eyes) < (RANGE + 125.0) * (RANGE + 125.0))
            {
                wanted[new Vector2I(n, -1000000)] = true;
            }
        }
        for (int i = 0; i < eyes.Count; i++)
        {
            Vector2 eye = eyes[i].AsVector2();
            Vector2I center = (Vector2I)(eye / (float)CELL).Floor();
            for (int x = -3; x < 4; x++)
            {
                for (int z = -3; z < 4; z++)
                {
                    wanted[center + new Vector2I(x, z)] = true;
                }
            }
        }
        foreach (Variant key in wanted.Keys)
        {
            if (active.ContainsKey(key))
            {
                continue;
            }
            DesertSite site = locate(key.AsVector2I(), terrain);
            if (site != null && distance_sq(site.center, eyes) < RANGE * RANGE)
            {
                populate(site, terrain);
                active[key] = site;
            }
        }
        obstacles.Clear();
        foreach (Variant siteValue in new GArray(active.Values))
        {
            DesertSite site = siteValue.As<DesertSite>();
            if (site.rocks.Length != 0 && distance_sq(site.center, eyes) < 150.0 * 150.0)
            {
                obstacles.Add(site.center, site.rocks);
            }
        }
        if (eyes.Count > 0) Trails.Refresh(terrain, eyes, obstacles);
        revision += 1;
        return true;
    }

    public void follow(Sand terrain, Vector2 wild, GArray riders)
    {
        if (world_seed != terrain.world_seed)
        {
            reset(terrain, wild);
        }
        // A long ride calls this at 120 Hz. Reuse the active district
        // between cell crossings and skip both transient position arrays.
        bool same = riders.Count == centers.Count;
        if (same)
        {
            for (int i = 0; i < riders.Count; i++)
            {
                Vector3 p = riders[i].As<Machine>().p;
                if (new Vector2I((int)Math.Floor((double)(p.X / 51.0)), (int)Math.Floor((double)(p.Z / 51.0))) != centers[i].AsVector2())
                {
                    same = false;
                    break;
                }
            }
            if (same)
            {
                return;
            }
        }
        GArray eyes = new GArray();
        foreach (Variant riderValue in riders)
        {
            Machine rider = riderValue.As<Machine>();
            eyes.Add(new Vector2(rider.p.X, rider.p.Z));
        }
        refresh(terrain, eyes);
    }

    public void contact(Machine m)
    {
        obstacles.Contact(m.physics, m.sand.soil);
    }
}
