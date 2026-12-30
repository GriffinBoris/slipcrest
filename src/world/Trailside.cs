using Godot;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

/// <summary>Small clusters indexed along the survey. Generate each only
/// when a rider approaches. Placement and contacts share the same cache,
/// independent of which camera, if any, is drawing the cluster.</summary>
internal sealed class Trailside
{
    internal static readonly string[] Boards = SundialTrail.All.Select((_, i) => $"route{i}").ToArray();
    internal static readonly string[] Rocks = ["blockA", "blockB", "blockC"];

    private readonly record struct Site(int Trail, float Station, Vector2 Center, Vector2 Along,
        bool Sign, bool Post);
    private sealed record Group((string Kind, Transform3D Pose)[] Art, Vector4[] Stones);

    private static readonly Site[] Sites = Locations();
    private readonly Group?[] _cache = new Group[Sites.Length];
    internal readonly List<(string Kind, Transform3D Pose)> Visible = [];

    private static Site[] Locations()
    {
        List<Site> items = [];
        for (int i = 0; i < SundialTrail.All.Length; i++)
        {
            var trail = SundialTrail.All[i];
            void SiteAt(float s, bool board, bool stake, int sign = 1)
            {
                items.Add(new(i, s, trail.At(s), trail.Forward(s) * sign, board, stake));
            }
            SiteAt(i == 0 ? 8 : 28, true, false);
            SiteAt(trail.Length - 28, true, false, -1);
            int count = (int)Ceiling(trail.Length / 16);
            for (int j = 1; j < count; j++)
                SiteAt(trail.Length * j / count, false, j % 4 == 0 && j < count - 2);
        }
        return items.ToArray();
    }

    public void Reset()
    {
        Array.Clear(_cache);
        Visible.Clear();
    }

    public void Refresh(Sand sand, GArray eyes, World.WorldContacts contacts)
    {
        Visible.Clear();
        // At most two local cameras. Hoist the Variant reads outside the
        // station loop. Remote peers never change a local rider's geology.
        var first = eyes[0].AsVector2();
        var second = eyes.Count > 1 ? eyes[1].AsVector2() : first;
        for (int i = 0; i < Sites.Length; i++)
        {
            ref readonly var site = ref Sites[i];
            float d2 = Min(first.DistanceSquaredTo(site.Center), second.DistanceSquaredTo(site.Center));
            float range = site.Sign ? 367 : 246;
            if (d2 > range * range) continue;
            var group = _cache[i] ??= Populate(sand.field, site, sand.world_seed, i);
            if (group.Stones.Length > 0 && d2 < 153 * 153) contacts.Add(site.Center, group.Stones);
            Visible.AddRange(group.Art);
        }
    }

    /// <summary>All groups of one area for the distant view.</summary>
    internal static void Survey(Sand sand, Rect2 area, List<World.Horizon.Stop> into)
    {
        for (int i = 0; i < Sites.Length; i++)
            if (area.HasPoint(Sites[i].Center))
                into.Add(new(Sites[i].Center, [.. Populate(sand.field, Sites[i], sand.world_seed, i).Art]));
    }

    private static Group Populate(TerrainField field, Site site, int seed, int ordinal)
    {
        List<(string, Transform3D)> props = [];
        List<Vector4> rocks = [];
        var rng = new Random(unchecked((int)0x39b93125 ^ seed * 133123 ^ ordinal * 7877));
        float Range(float a, float b) => a + rng.NextSingle() * (b - a);
        float Ground(Vector2 p) => (float)field.Base(p.X, p.Y);
        var center = site.Center;
        var left = new Vector2(site.Along.Y, -site.Along.X);
        float yaw = Mathf.Atan2(site.Along.X, site.Along.Y);
        if (site.Sign || site.Post)
        {
            // The first board faces the drop. At other forks, leave the
            // inside of the bend clear and avoid planting on another path.
            float side = site.Sign || ordinal % 3 != 0 ? -1 : 1;
            if (site.Trail == 0 && site.Sign && site.Station < 20) side = 1;
            var at = center + left * (side * (site.Sign ? 6.4f : 5.35f));
            if (TerrainField.Trail(at.X, at.Y) < 4.6f)
            {
                at = center - (at - center);
                side = -side;
            }
            if (TerrainField.Trail(at.X, at.Y) > 4.1f)
            {
                float toe = Ground(at);
                string key = site.Sign ? Boards[site.Trail] : "marker";
                var turn = new Basis(Vector3.Up, yaw + side * .21f);
                props.Add((key, new Transform3D(turn, new(at.X, toe, at.Y))));
            }
        }
        if (site.Sign || site.Trail == 0 && site.Station < 125) return new(props.ToArray(), []);

        // Material broken off the cliff accumulates at the foot of the
        // wall. Finer debris extends farther from the rock. Vegetation
        // groups in sheltered pockets rather than along uniform road edges.
        for (int side = -1; side <= 1; side += 2)
        {
            var toe = center + left * side * Range(9.4f, 20f) + site.Along * Range(-7, 7);
            if (TerrainField.Trail(toe.X, toe.Y) < 7) continue;
            float baseY = Ground(center);
            var bank = center + left * (side * 26f);
            float relief = Ground(bank) - baseY;
            float rock = TerrainField.Sundial(bank.X, bank.Y).X;
            float stress = Max(rock, Mathf.SmoothStep(3, 17, relief));
            bool talus = rng.NextSingle() < .17f + .68f * stress;
            if (!talus && rng.NextSingle() > .62f) continue;
            int count = talus ? rng.Next(4, 12) : rng.Next(2, 6);
            for (int j = 0; j < count; j++)
            {
                var p = toe + site.Along * Range(-5.7f, 5.7f) + left * Range(-4.1f, 4.1f);
                float ride = (float)TerrainField.Trail(p.X, p.Y);
                if (ride < 7 || TerrainField.Track(p.X, p.Y) > .16) continue;
                if (Abs(p.X) < 24 && p.Y is > -273 and < 655 ||
                    Abs(p.X + 484) < 28 && p.Y is > 343 and < 812) continue;
                float y = Ground(p);
                if (Abs(y - baseY) > 22) continue;
                float dx = (Ground(p + Vector2.Right) - Ground(p - Vector2.Right)) * .5f;
                float dz = (Ground(p + Vector2.Down) - Ground(p - Vector2.Down)) * .5f;
                float slope = Mathf.Sqrt(dx * dx + dz * dz);
                var position = new Vector3(p.X, y, p.Y);
                var basis = new Basis(Vector3.Up, Range(-Mathf.Pi, Mathf.Pi));
                if (talus)
                {
                    float scale = j == 0 ? Range(.57f, 1.14f) + stress * Range(.33f, 1.29f) :
                        Range(.17f, .48f) * (1 + stress * .81f);
                    if (ride < 6.8f + scale || slope > 1.72f) continue;
                    float tall = scale * Range(.62f, 1.13f);
                    position.Y -= scale * (.10f + .18f * slope);
                    basis = basis.ScaledLocal(new Vector3(scale, tall, scale * Range(.78f, 1.17f)));
                    var up = new Vector3(-dx, 1.35f, -dz).Normalized();
                    basis = new Basis(new Quaternion(Vector3.Up, up)) * basis;
                    props.Add((Rocks[rng.Next(Rocks.Length)], new(basis, position)));
                    if (scale >= .67f)
                        rocks.Add(new(position.X, position.Y + .28f * tall, position.Z, .81f * scale));
                }
                else
                {
                    if (slope > .52f || y > baseY + 3 || y < baseY - 11) continue;
                    bool tree = j == 0 && ride > 9 && rng.NextSingle() < .35f;
                    float scale = tree ? Range(.47f, .95f) : Range(.44f, 1.28f);
                    position.Y -= .09f;
                    props.Add((tree ? "tree" : "bush", new(basis.Scaled(Vector3.One * scale), position)));
                    if (tree) rocks.Add(new(position.X, position.Y + .67f, position.Z, scale * .47f));
                }
            }
        }
        return new(props.ToArray(), rocks.ToArray());
    }
}
