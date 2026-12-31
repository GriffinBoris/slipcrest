using Godot;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Simulation.Terrain;
using static System.MathF;

namespace Slipcrest.World;

/// <summary>Seeded groundcover: reeds in shallow water, ferns and salal in the
/// woods, and grass on open soil and behind the beaches.</summary>
internal sealed class BankPlants
{
    internal const int Size = 16;
    // The first far form, and where the last shrub is gone.
    internal const int Form = 13;
    internal const float Reach = 480;
    internal readonly record struct Clump(Vector3 Foot, float Scale, float Height, float Yaw, float Sun, int Kind)
    {
        internal Transform3D Frame { get; } = new(new Basis(Vector3.Up, Yaw).ScaledLocal(new(Scale, Height, Scale)), Foot);
    }
    // Shoots of one kind around a point.
    private readonly record struct Patch(Vector2 Center, int Kind, int Shoots, float Scale, float High, float Sun, uint Seed);
    private readonly List<Patch> _patches = new(24);
    private readonly Dictionary<Vector2I, Clump[]> _beds = [];
    private readonly Queue<Vector2I> _order = [];
    private readonly List<Clump> _buffer = new(144);

    internal void Reset()
    {
        _beds.Clear();
        _order.Clear();
    }

    private static float Next(ref uint n)
    {
        n ^= n << 13;
        n ^= n >> 17;
        n ^= n << 5;
        return (n >> 8) * (1f / 16777216);
    }

    // Reeds follow the still water of a lake or stream, or else the mean sea.
    private static float Level(Vector2 p) => (float)Island.Standing(p.X, p.Y) is > -60 and var level ? level : 0;

    internal Clump[] At(Vector2I cell, int seed)
    {
        if (_beds.TryGetValue(cell, out var line)) return line;
        if (_beds.Count >= 512) _beds.Remove(_order.Dequeue());
        Survey(cell, seed);
        foreach (var patch in _patches) Shoots(patch);
        _order.Enqueue(cell);
        return _beds[cell] = _buffer.ToArray();
    }

    /// <summary>The far forms of one cell. One card stands for three tufts.</summary>
    internal void Grow(Vector2I cell, int seed, PlantList into)
    {
        Survey(cell, seed);
        int shrubs = _buffer.Count;
        foreach (var patch in _patches) Shoots(patch);
        for (int i = 0; i < _buffer.Count; i += i < shrubs ? 1 : 3)
        {
            var plant = _buffer[i];
            // Far tufts thin out one by one. The ground keeps their colour.
            float key = Mathf.PosMod(plant.Yaw * 31, 1), far = i < shrubs ? Reach : 90 + 290 * key * key * key;
            into.Add(plant.Frame, Colors.White * plant.Sun, Form + plant.Kind, 0, ForestView.CoverNear, far);
        }
    }

    private static float Ground(Vector2 p) => (float)(Island.Height(p.X, p.Y) + Relief.Lift(p.X, p.Y));
    private static readonly TerrainField Relief = new();

    // How deep a place lies below the ground a few metres around it.
    private static float Hollow(Vector2 p)
    {
        double ring = 0;
        for (int i = 0; i < 4; i++)
        {
            var side = p + Vector2.FromAngle(i * Mathf.Pi / 2) * 5;
            ring += .25 * Island.Height(side.X, side.Y);
        }
        return Mathf.SmoothStep(.12f, .6f, (float)(ring - Island.Height(p.X, p.Y)));
    }

    private void Survey(Vector2I cell, int seed)
    {
        _buffer.Clear();
        _patches.Clear();
        uint n = unchecked((uint)cell.X * 0x46649135u ^ (uint)cell.Y * 0x27d4eb2du ^ (uint)seed ^ 0x11fe33e3u);
        float Rand() => Next(ref n);
        var corner = (Vector2)(cell * Size);
        for (int group = 0; group < 24; group++)
        {
            var center = corner + new Vector2(Rand(), Rand()) * Size;
            float ground = (float)Island.Height(center.X, center.Y);
            if (ground < -.135f || Island.Wear(center.X, center.Y) > .2) continue;
            float wood = (float)Island.Share(center.X, center.Y, Soil.Litter), mud = (float)Island.Share(center.X, center.Y, Soil.Mud);
            float turf = (float)Island.Share(center.X, center.Y, Soil.Turf), growth = (float)Island.Growth(center.X, center.Y);
            float level = Level(center);
            bool water = ground < level + .255f && (level != 0 || mud > .3f);
            // Nothing roots in brine or at a boiling pool.
            if (water && Island.Share(center.X, center.Y, Soil.Salt) > .3) continue;
            if (ground < level - .3f || !water && ground < 1.4f) continue;
            float cover = CoastalForest.Noise(center.X * .114f, center.Y * .107f, 7608);
            float meadow = CoastalForest.Noise(center.X * .048f, center.Y * .076f, 358);
            float density = water ? .86f : wood * growth * .83f + turf * (.2f + growth) + mud * .3f;
            // Grass holds the lee of a beach that carries a little soil.
            if (density < .1f) density = .5f * Mathf.SmoothStep(.02f, .3f, growth);
            // On lava, soil gathers only in the cracks and hollows.
            float lava = (float)Island.Share(center.X, center.Y, Soil.Lava), crack = lava > .15f ? Hollow(center) : 1;
            density *= Mathf.Lerp(1, crack, lava);
            if (Rand() > density * Mathf.SmoothStep(.12f, .57f, cover * .63f + meadow * .37f)) continue;
            float habitat = CoastalForest.Habitat(center.X, center.Y);
            int kind = water ? 2 : wood < .4f ? 0 : habitat > .41f && Rand() < .58f ? 3 : Rand() < .83f ? 1 : 0;
            int shoots = (int)(Rand() * 11) + (water ? 9 : 8);
            float scale = (.63f + .75f * Rand()) * (kind == 1 ? .57f : kind == 0 ? .77f : .92f);
            float high = kind == 2 ? 1.41f : kind == 3 ? .89f : .83f;
            float light = (.68f + Rand() * .48f) * (1 - .3f * habitat) * (1 - .5f * lava);
            _patches.Add(new(center, kind, shoots, scale, high, light, n));
        }
        // Salal and young alder close the edge of each stand. Riders push through.
        for (int i = 0; i < 16; i++)
        {
            var p = corner + new Vector2(Rand(), Rand()) * Size;
            float pick = Rand(), size = Rand(), turn = Rand() * Tau, sun = Rand();
            float habitat = CoastalForest.Habitat(p.X, p.Y);
            if (habitat < .10f) continue;
            float edge = Mathf.SmoothStep(.10f, .34f, habitat) * (1 - .62f * Mathf.SmoothStep(.58f, .95f, habitat));
            float patch = Mathf.SmoothStep(.30f, .62f, CoastalForest.Noise(p.X * .083f, p.Y * .091f, 2291));
            if (pick > edge * patch * .92f) continue;
            float y = Ground(p);
            if (y < Level(p) + .3f) continue;
            bool alder = Rand() < .2f + .3f * (float)Island.Moisture(p.X, p.Y);
            float scale = (alder ? .72f : .78f) + .62f * size * size;
            if (Groundwork.Covered(p.X, p.Y, .5f)) continue;
            _buffer.Add(new(new Vector3(p.X, y - .03f, p.Y), scale * (.92f + .3f * sun), scale, turn, .72f + .42f * sun, alder ? 5 : 4));
        }
    }

    private void Shoots(in Patch patch)
    {
        uint n = patch.Seed;
        float Rand() => Next(ref n);
        int kind = patch.Kind;
        for (int j = 0; j < patch.Shoots; j++)
        {
            float a = Rand() * Tau;
            float radius = (kind == 2 ? 1.69f : 2.82f) * Rand();
            var p = patch.Center + new Vector2(Cos(a), Sin(a)) * radius;
            float y = Ground(p), rise = y - Level(p);
            if (rise < -.3f || kind == 2 && rise > .37f || kind != 2 && rise < .03f || Rand() < 4 * Island.Wear(p.X, p.Y)) continue;
            float height = patch.High * patch.Scale * (.63f + .48f * Rand());
            float size = patch.Scale * (.7f + .65f * Rand());
            if (Groundwork.Covered(p.X, p.Y, .3f)) continue;
            _buffer.Add(new(new Vector3(p.X, y - .026f, p.Y), size, height, Rand() * Tau, patch.Sun * (.8f + .45f * Rand()), kind));
        }
    }
}
