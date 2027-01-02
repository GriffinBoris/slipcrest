#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;

namespace Slipcrest.Runtime;

/// <summary>Loose things that stand on the island: camps at the places, and groves,
/// bushes and broken rock wherever the materials call for them.</summary>
public partial class DesertMap : RefCounted
{
    public const int GROVE = 0;
    public const int CAMP = 1;
    public const int STEPPE = 2;
    public const int SCREE = 3;
    public const double CELL = 176.0;
    public const double RANGE = 510.0;
    public const double KEEP = 618.0;
    public const int SALT = 0x78af37;
    private const int Named = -1000000;
    private static readonly string[] Prefix =
    [
        "Tern", "Fox", "Split", "Amber", "Driftwood", "Low", "Blue", "Wren", "Echo",
        "Moon", "Salt", "Cinder", "Long", "Copper", "Sun", "White", "High", "Fern"
    ];
    private static readonly string[][] Suffix =
        [["Grove", "Palms", "Hollow"], ["Station", "Outpost", "Camp"], ["Meadow", "Rise", "Vale"], ["Breaks", "Shelf", "Stones"]];
    internal readonly Dictionary<Vector2I, DesertSite> Sites = [];
#if DEBUG
    public Godot.Collections.Dictionary<Vector2I, DesertSite> active => new(Sites);
#endif
    private readonly List<Vector2I> _centers = [], _expired = [];
    private readonly HashSet<Vector2I> _wanted = [];
    public int world_seed = -1;
    public int revision = 0;
    public WorldContacts obstacles = new WorldContacts();

    public void reset(Sand terrain)
    {
        Sites.Clear();
        obstacles.Clear();
        _centers.Clear();
        world_seed = terrain.world_seed;
    }

    public RandomNumberGenerator _stream(Vector2I key) => new()
    {
        Seed = (ulong)((key.X * 73856093) ^ (key.Y * 19349663) ^ (world_seed * 83492791) ^ SALT)
    };

    public static double distance_sq(Vector2 p, GArray eyes)
    {
        double d = double.PositiveInfinity;
        for (int i = 0; i < eyes.Count; i++) d = Math.Min(d, eyes[i].AsVector2().DistanceSquaredTo(p));
        return d;
    }

    /// <summary>Starts, tracks, the airstrip and pans stay clear.</summary>
    public bool @protected(Vector2 p)
    {
        foreach (ref readonly var place in Places.All)
            if (p.DistanceSquaredTo(place.At) < 34 * 34) return true;
        if (Groundwork.Taken(p.X, p.Y, 8)) return true;
        if (Island.Share(p.X, p.Y, Soil.Salt) > .3) return true;
        for (int i = 0; i < 4; i++)
        {
            var q = p + Vector2.FromAngle(Mathf.Pi / 2 * i) * 4.5f;
            if (Island.Wear(q.X, q.Y) > .06) return true;
        }
        return false;
    }

    private static double Grade(Vector2 p, float reach = 3) => new Vector2(
        (float)(Island.Height(p.X + reach, p.Y) - Island.Height(p.X - reach, p.Y)),
        (float)(Island.Height(p.X, p.Y + reach) - Island.Height(p.X, p.Y - reach))).Length() / (2 * reach);

    private static double Rock(Vector2 p) => Island.Share(p.X, p.Y, Soil.Lava)
        + Island.Share(p.X, p.Y, Soil.Sandstone) + Island.Share(p.X, p.Y, Soil.Gravel);

    // Above the reach of the tide, and out of lakes and streams.
    private static bool Dry(Vector2 p)
    {
        double h = Island.Height(p.X, p.Y);
        return h > 2.6 && h > Island.Standing(p.X, p.Y) + .5;
    }

    public DesertSite locate(Vector2I key)
    {
        var rng = _stream(key);
        var site = new DesertSite { key = key, seed_id = (int)rng.Randi(), yaw = rng.RandfRange(-Mathf.Pi, Mathf.Pi) };
        if (key.Y == Named)
        {
            ref readonly var place = ref Places.All[key.X];
            site.center = place.At + Vector2.One * 60;
            // Camp on the most level dry spot around the start.
            double best = double.PositiveInfinity;
            for (int i = 0; i < 20; i++)
            {
                var p = place.At + Vector2.FromAngle(i * 2.4f) * (52 + 2.5f * i);
                if (!Dry(p) || @protected(p)) continue;
                double cost = Grade(p, 8) + .008 * i;
                if (cost < best) (best, site.center) = (cost, p);
            }
            site.style = place.Camp && best < .3 ? CAMP : Style(site.center, 0) ?? SCREE;
            site.wildlife = best == double.PositiveInfinity ? 0 : place.Herd ? 2 : 1;
            site.balloon = place.Balloon;
            site.whirlwind = place.Dust;
        }
        else
        {
            site.center = ((Vector2)key + new Vector2(.5f + rng.RandfRange(-.36f, .36f), .5f + rng.RandfRange(-.36f, .36f))) * (float)CELL;
            if (!Places.Contains(site.center) || !Dry(site.center) || @protected(site.center)
                || Style(site.center, rng.Randf()) is not { } style) return null;
            site.style = style;
            site.wildlife = rng.Randf() < .3 ? style == STEPPE ? 2 : 1 : 0;
            site.balloon = rng.Randf() < .008;
            site.whirlwind = style == SCREE && rng.Randf() < .1;
        }
        site.title = Prefix[rng.RandiRange(0, Prefix.Length - 1)] + " " + Suffix[site.style][rng.RandiRange(0, 2)];
        return site;
    }

    // What grows or lies here follows from the ground. Open dunes, mud and woods
    // hold nothing of their own.
    private static int? Style(Vector2 p, float chance)
    {
        if (Rock(p) > .5) return chance < .8 ? SCREE : null;
        if (Island.Share(p.X, p.Y, Soil.Turf) > .5) return chance < .75 ? STEPPE : null;
        bool shore = Island.Inland(p.X, p.Y) < 110 || Island.Standing(p.X, p.Y) > -60;
        return Island.Share(p.X, p.Y, Soil.Sand) > .5 && shore && Island.Height(p.X, p.Y) < 34 && chance < .4 ? GROVE : null;
    }

    public void populate(DesertSite site)
    {
        var rng = new RandomNumberGenerator { Seed = (ulong)site.seed_id };
        var p = site.center;
        float Turn() => rng.Randf() * Mathf.Tau;
        if (site.style == CAMP)
        {
            for (int i = 0; i < rng.RandiRange(1, 3); i++)
            {
                var q = p + new Vector2(i * 10, rng.RandfRange(-1, 1)).Rotated((float)-site.yaw);
                // Neighbours open toward each other.
                _add(site, i % 2 == 0 ? "tent" : "shelter", q, site.yaw + (i % 2 == 0 ? Math.PI : 0), 1);
            }
            _add(site, "mast", p + new Vector2(-6, 2), site.yaw, 1);
            _add(site, "lamp", p + new Vector2(-6, 2), site.yaw, 1);
        }
        else if (site.style is GROVE or STEPPE)
        {
            bool grove = site.style == GROVE;
            for (int i = 0; i < (grove ? rng.RandiRange(5, 11) : rng.RandiRange(1, 4)); i++)
                _add(site, grove ? "palm" : "tree", p + Vector2.FromAngle(Turn()) * Mathf.Sqrt(i) * (grove ? 6 : 11), Turn(), rng.RandfRange(.68f, 1.32f));
        }
        // Strewn lays out its stones.
        if (site.style == SCREE) return;
        for (int i = 0; i < rng.RandiRange(4, 12); i++)
            _add(site, "bush", p + Vector2.FromAngle(Turn()) * rng.RandfRange(10, 34), Turn(), rng.RandfRange(.43f, 1.61f));
    }

    // Every site of the island has a number.
    private const int Side = 32, Cells = Side * Side;
    private static int Number(Vector2I key) => key.Y == Named ? Cells + key.X : (key.Y + Side / 2) * Side + key.X + Side / 2;

    private static IEnumerable<(int Number, DesertSite Site)> All(DesertMap map)
    {
        for (int n = 0; n < Cells + Places.All.Length; n++)
            if (map.locate(n < Cells ? new(n % Side - Side / 2, n / Side - Side / 2) : new(n - Cells, Named)) is { } site) yield return (n, site);
    }

    /// <summary>Every site of broken rock with its number: one large block and smaller ones
    /// around it.</summary>
    internal static IEnumerable<(int Site, Vector2 Center, List<Transform3D> Stones)> Breaks()
    {
        var map = new DesertMap { world_seed = 0 };
        foreach (var (n, site) in All(map))
        {
            if (site.style != SCREE) continue;
            var rng = new RandomNumberGenerator { Seed = (ulong)site.seed_id };
            var stones = new List<Transform3D>();
            for (int i = 0; i < rng.RandiRange(5, 14); i++)
            {
                var p = site.center + Vector2.FromAngle(rng.Randf() * Mathf.Tau) * Mathf.Sqrt(i) * rng.RandfRange(2, 6);
                float yaw = rng.Randf() * Mathf.Tau, size = i == 0 ? rng.RandfRange(.9f, 2.1f) : rng.RandfRange(.2f, .9f);
                double slope = Grade(p);
                if (!Dry(p) || map.@protected(p) || slope > 1.1 || Rock(p) < .2) continue;
                var point = new Vector3(p.X, (float)(Groundwork.Ground(p.X, p.Y) - size * (.1 + .18 * slope)), p.Y);
                stones.Add(new(Level(p, yaw).Scaled(Vector3.One * size), point));
            }
            yield return (n, site.center, stones);
        }
    }

    /// <summary>Everything that grows at the sites, by its name.</summary>
    internal static IEnumerable<(uint Key, string Kind, Transform3D Pose)> Plants()
    {
        var map = new DesertMap { world_seed = 0 };
        foreach (var (_, site) in All(map))
        {
            map.populate(site);
            foreach (var (kind, pose, key) in site.Landmarks)
                if (key != 0) yield return (key, kind, pose);
        }
    }

    // Turned by an angle and as steep as the ground.
    private static Basis Level(Vector2 p, float yaw)
    {
        Func<double, double, double> ground = Groundwork.Ground;
        var normal = new Vector3((float)(ground(p.X - 3, p.Y) - ground(p.X + 3, p.Y)), 6, (float)(ground(p.X, p.Y - 3) - ground(p.X, p.Y + 3))).Normalized();
        return new Basis(new Quaternion(Vector3.Up, normal)) * new Basis(Vector3.Up, yaw);
    }

    public void _add(DesertSite site, string kind, Vector2 p, double yaw, double size)
    {
        bool plant = kind is "tree" or "palm" or "bush";
        if (!Dry(p) || @protected(p) || Grade(p) > (plant ? .6 : .4)) return;
        var point = new Vector3(p.X, (float)Groundwork.Ground(p.X, p.Y), p.Y);
        var frame = plant || kind is "mast" or "lamp" ? new Basis(Vector3.Up, (float)yaw) : Level(p, (float)yaw);
        if (plant) point.Y -= .06f;
        var pose = new Transform3D(frame.Scaled(Vector3.One * (float)size), point);
        site.Landmarks.Add((kind, pose, plant && world_seed == 0 ? Timber.Name(Number(site.key), site.Landmarks.Count) : 0));
        // The renderer and these contact spheres share one placement, even without a GPU.
        if (kind == "mast")
            for (int i = 0; i < 9; i++) Sphere(new(0, i + .5f, 0), 1.1 - .07 * i);
        else if (kind is "tent" or "shelter")
            for (int i = -1; i <= 1; i++) Sphere(new(0, 1, 1.5f * i), 1.55);

        void Sphere(Vector3 at, double radius)
        {
            var c = pose * at;
            site.rocks = [.. site.rocks, new(c.X, c.Y, c.Z, (float)(radius * size))];
        }
    }

    public bool refresh(Sand terrain, GArray eyes)
    {
        bool same = _centers.Count == eyes.Count;
        for (int i = 0; i < eyes.Count && same; i++)
            same = _centers[i] == (Vector2I)(eyes[i].AsVector2() / 51).Floor();
        if (same) return false;
        _centers.Clear();
        _expired.Clear();
        foreach (var (key, site) in Sites)
            if (distance_sq(site.center, eyes) > KEEP * KEEP) _expired.Add(key);
        foreach (var key in _expired) Sites.Remove(key);
        _wanted.Clear();
        for (int n = 0; n < Places.All.Length; n++)
            if (distance_sq(Places.All[n].At, eyes) < (RANGE + 125.0) * (RANGE + 125.0)) _wanted.Add(new(n, Named));
        for (int i = 0; i < eyes.Count; i++)
        {
            var eye = eyes[i].AsVector2();
            _centers.Add((Vector2I)(eye / 51).Floor());
            var center = (Vector2I)(eye / (float)CELL).Floor();
            for (int x = -3; x < 4; x++)
                for (int z = -3; z < 4; z++) _wanted.Add(center + new Vector2I(x, z));
        }
        foreach (var key in _wanted)
        {
            if (Sites.ContainsKey(key)) continue;
            if (locate(key) is { } site && distance_sq(site.center, eyes) < RANGE * RANGE)
            {
                populate(site);
                Sites[key] = site;
            }
        }
        obstacles.Clear();
        foreach (var site in Sites.Values)
            if (site.rocks.Length != 0 && distance_sq(site.center, eyes) < 150.0 * 150.0) obstacles.Add(site.center, site.rocks);
        revision += 1;
        return true;
    }

    public void follow(Sand terrain, GArray riders)
    {
        if (world_seed != terrain.world_seed) reset(terrain);
        // A long ride calls this at 120 Hz. Reuse the active district
        // between cell crossings and skip both transient position arrays.
        bool same = riders.Count == _centers.Count;
        for (int i = 0; i < riders.Count && same; i++)
        {
            var p = riders[i].As<Machine>().p;
            same = (Vector2I)(new Vector2(p.X, p.Z) / 51).Floor() == _centers[i];
        }
        if (same) return;
        var eyes = new GArray();
        foreach (Variant value in riders)
        {
            var rider = value.As<Machine>();
            eyes.Add(new Vector2(rider.p.X, rider.p.Z));
        }
        refresh(terrain, eyes);
    }

    /// <summary>Whether nothing that stands at the sites is within so many metres.</summary>
    internal bool Clear(Vector3 at, float reach) => obstacles.Deepest(at, Vector3.Forward, reach, 0).W <= 0
        && !Sites.Values.Any(site => site.Landmarks.Any(thing => thing.Kind is "palm" or "tree" && thing.Pose.Origin.DistanceTo(at) < reach + .5f));

    public void contact(Machine m)
    {
        obstacles.Contact(m.physics, m.sand.soil);
    }
}
