using Godot;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Runtime;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.World;

// Colonies belong to the survey. Each eye selects its own nearest plants from
// the same deterministic population, even when riders separate, and every eye
// shares the far forms of all plants of the world.
public partial class VegetationWorld : RefCounted
{
    internal const int Tuft = 0, Yucca = 1, Creosote = 2, Snag = 3, Tamarisk = 4;
    // The mesh of each model and where it hands over to its far form. Plants of
    // one kind take different models, so neighbours never look alike.
    internal static readonly (string Name, float Near)[] Models =
        [("tuft", 26), ("yucca", 28), ("creosote", 32), ("creosote_low", 32), ("creosote_old", 32), ("snag", 28), ("snag_low", 28), ("tamarisk", 36), ("tamarisk_old", 36), ("sage", 28)];
    private const int Cell = 24, MaxCells = 512, Side = 384;
    // Streams, cliff feet and moving sand every 16 m. See tools/runoff.py.
    private static readonly byte[] Runoff = TerrainField.Read("runoff", Side * Side * 3);
    private static readonly Vector2 Wind = new(-.357f, .934f);
    private readonly record struct Plant(int Kind, Vector3 Position, Color Appearance);
    private readonly Dictionary<Vector2I, Plant[]> _colonies = new();
    private readonly Queue<Vector2I> _order = new();
    private readonly RandomNumberGenerator _rng = new();
    private readonly List<Plant> _plants = new(36);

    internal readonly BankPlants Banks = new();
    internal readonly Horizon Horizon = new();
    private PlantBlocks? _dry, _bank, _woods, _groves, _bushes;

    internal PlantBlocks Dry(Sand world) => _dry ??= new(Cell, 8, 780, 320, 1, false, (key, into) => Grow(world.field, world.world_seed, key, into));
    internal PlantBlocks Bank(Sand world) => _bank ??= new(BankPlants.Size, 12, BankPlants.Reach, 180, 1, false, (key, into) => Banks.Grow(key, world.world_seed, into));
    internal PlantBlocks Woods(Sand world) => _woods ??= new(CoastalForest.Size, 8, 2300, 0, 1, true, (key, into) => ForestView.Grow(world.soil.Forest, key, into));
    internal PlantBlocks Groves(Sand world) => _groves ??= new(Horizon.Cell, 4, 2100, 0, 10, true, (key, into) => Horizon.Grow(world, key, true, into));
    internal PlantBlocks Bushes(Sand world) => _bushes ??= new(Horizon.Cell, 2, 600, 0, 10, false, (key, into) => Horizon.Grow(world, key, false, into));

    public void Clear()
    {
        _colonies.Clear();
        Banks.Reset();
        Horizon.Clear();
        _order.Clear();
        _dry = _bank = _woods = _groves = _bushes = null;
    }

    private static bool Open(TerrainField field, Vector2 p)
    {
        if (p.Y < Coast.Blend)
        {
            var zone = Coast.Sample(p.X, p.Y);
            if (zone.Y < 49 || zone.X > .16 || zone.X < -.23) return false;
        }
        if (Abs(p.X) < 6 && Abs(p.Y - 123) < 288
            || Abs(p.X + 484) < 14 && Abs(p.Y - 575) < 215 || Abs(p.X - 149) < 62 && Abs(p.Y + 123) < 142) return false;
        if (p.DistanceSquaredTo(TerrainField.Garage) < 2240 || p.DistanceSquaredTo(TerrainField.Mine) < 2240) return false;
        return TerrainField.Track(p.X, p.Y) <= .33 && !(Slab.At(p.X, p.Y)?.Rock(p.X, p.Y) > .25);
    }

    // Small, connected stands of grass and scrub on the capillary fringe.
    // Use the same density budget, tire flattening and distance fade as dry plants.
    private void Fringe(TerrainField field, Vector2I key)
    {
        for (int i = 0; i < 12; i++)
        {
            var p = ((Vector2)key + new Vector2(_rng.Randf(), _rng.Randf())) * Cell;
            if (Abs(p.X-Wash.X) < 8 || Abs(field.Base(p.X,p.Y)-Wash.Level-.25) > .44) continue;
            int count = _rng.RandiRange(8, 18);
            var direction = Vector2.FromAngle(_rng.Randf() * Mathf.Tau);
            for (int j = 0; j < count; j++)
            {
                var q = p + direction * _rng.Randfn(0, 2.1f) + direction.Orthogonal() * _rng.Randfn(0, .82f);
                double y = field.Base(q.X,q.Y) + field.Surface(q.X,q.Y).X;
                if (y < Wash.Level-.08 || y > Wash.Level+.93) continue;
                bool woody = y > Wash.Level+.22 && _rng.Randf() < .19;
                float size = _rng.RandfRange(.76f, 1.81f);
                var variation = new Color(_rng.Randf(), size, _rng.RandfRange(.83f, 1.25f), _rng.Randf());
                _plants.Add(new(woody ? 1 : 0, new(q.X,(float)y-.032f,q.Y), variation));
            }
        }
    }

    private Plant[] Colony(TerrainField field, long seed, Vector2I key)
    {
        if (_colonies.TryGetValue(key, out var cached)) return cached;
        if (_order.Count == MaxCells) _colonies.Remove(_order.Dequeue());
        _order.Enqueue(key);
        Survey(field, seed, key);
        return _colonies[key] = _plants.ToArray();
    }

    private void Survey(TerrainField field, long seed, Vector2I key)
    {
        _plants.Clear();
        _rng.Seed = (ulong)(seed * 9840357L ^ key.X * 73856093L ^ key.Y * 19349663L ^ 195298L);
        if (field.Flooded && Abs(key.X*Cell+Cell/2-Wash.X)<106 && Abs(key.Y*Cell+Cell/2-Wash.Z)<86)
        {
            Fringe(field,key);
            return;
        }
        for (int i = 0; i < 3; ++i)
        {
            var p = ((Vector2)key + new Vector2(_rng.Randf(), _rng.Randf())) * Cell;
            if (!Open(field, p)) continue;
            double h = field.Base(p.X, p.Y);
            var ahead = p + Wind * 12;
            var back = p - Wind * 12;
            double h1 = field.Base(ahead.X, ahead.Y), h2 = field.Base(back.X, back.Y);
            double high = field.Base(p.X + 9.0, p.Y) - field.Base(p.X - 9.0, p.Y);
            double grade = new Vector2((float)(high / 18), (float)((h1 - h2) / 24)).Length();
            double basin = Smooth(-1.3, 3.6, (h2 + h1) * .5 - h), lee = Smooth(-.1, 4, h2 - h);
            double moisture = Clamp(.17 + .47 * basin + .3 * lee + .42 * field.Flow(p.X, p.Y).B + .4 * Water(p).X + .37 * (1 - Smooth(15, 45, h)), 0, 1);
            double cover = moisture * (1 - Smooth(.16, .44, grade)) * (1 - .8 * Water(p).Z);
            if (_rng.Randf() > cover) continue;
            var tangent = new Vector2((float)(h2 - h1), (float)high).Normalized();
            var line = Wind.Lerp(Wind.Dot(tangent) > 0 ? tangent : -tangent, .48f).Normalized();
            int count = _rng.RandiRange(3, 7 + (int)(cover * 6));
            for (int j = 0; j < count; ++j)
            {
                bool woody = j == 0 || _rng.Randf() < .11;
                var offset = line * _rng.Randfn(1.1f, 3.8f) + line.Orthogonal() * _rng.Randfn(0, 1.69f);
                var q = p + offset;
                if (!Open(field, q)) continue;
                double bed = field.Base(q.X, q.Y);
                if (Abs(h - bed) > .43 * offset.Length() + .12) continue;
                bed += field.Surface(q.X, q.Y).X;
                double size = _rng.RandfRange(.48f, 1.32f) * (.6 + .6 * moisture) * (1 - .48 * Smooth(2, 9, offset.Length()));
                if (woody) size *= _rng.RandfRange(.63f, 1.05f);
                var data = new Color(_rng.Randf(), (float)size, (float)moisture, _rng.Randf());
                _plants.Add(new Plant(woody ? 1 : 0, new Vector3(q.X, (float)(bed - .03), q.Y), data));
            }
        }
        Shrubs(field, key);
    }

    private static Vector3 Water(Vector2 p)
    {
        float u = Mathf.Clamp(p.X / 16 + Side / 2, 0, Side - 1.01f), v = Mathf.Clamp(p.Y / 16 + Side / 2, 0, Side - 1.01f);
        int i = (int)u, j = (int)v;
        Vector3 At(int n) => new(Runoff[n], Runoff[n + 1], Runoff[n + 2]);
        int row = (j * Side + i) * 3;
        return At(row).Lerp(At(row + 3), u - i).Lerp(At(row + Side * 3).Lerp(At(row + Side * 3 + 3), u - i), v - j) / 255;
    }

    /// <summary>Open shrub land. Bushes stand in loose groups where runoff sinks
    /// in: along dry streams, at the foot of a cliff and in the hollows between
    /// dunes. Moving sand, salt, rock and steep faces stay bare.</summary>
    private void Shrubs(TerrainField field, Vector2I key)
    {
        var corner = (Vector2)(key * Cell);
        for (int group = 0; group < 3; group++)
        {
            var center = corner + new Vector2(_rng.Randf(), _rng.Randf()) * Cell;
            float pick = _rng.Randf(), order = _rng.Randf();
            int count = 2 + (int)(_rng.Randf() * 5);
            var water = Water(center);
            double h = field.Base(center.X, center.Y), ring = 0;
            for (int i = 0; i < 4; i++)
            {
                var side = center + Vector2.FromAngle(i * Mathf.Pi / 2) * 34;
                ring += .25 * field.Base(side.X, side.Y);
            }
            double hollow = Smooth(.2, 3.4, ring - h), patch = Smooth(.38, .70, .65 * CoastalForest.Noise(center.X * .0071f, center.Y * .0063f, 911)
                + .35 * CoastalForest.Noise(center.X * .031f, center.Y * .027f, 477));
            double plain = patch * (.16 + .55 * hollow) * (1 - .93 * water.Z) + .20 * hollow * hollow * water.Z;
            double cover = (1 - (1 - plain) * (1 - .62 * water.Y) * (1 - .85 * water.X)) * (1 - TerrainField.Playa(center.X, center.Y));
            if (pick > cover) continue;
            for (int j = 0; j < count; j++)
            {
                // The first and largest bush holds the middle. Later ones need room.
                float a = _rng.Randf() * Mathf.Tau, size = _rng.Randf(), look = _rng.Randf(), fade = _rng.Randf(), kindred = _rng.Randf();
                var p = center + Vector2.FromAngle(a) * (j == 0 ? 0 : 1.8f + 2.3f * j * (.5f + .5f * size));
                if (!Open(field, p)) continue;
                double bed = field.Base(p.X, p.Y);
                double slope = Max(Abs(field.Base(p.X + 2, p.Y) - bed), Abs(field.Base(p.X, p.Y + 2) - bed)) / 2;
                if (slope > .42 || water.X > .15f && Channel(field, p, bed)) continue;
                bool river = water.X > .3f && kindred < .25f + .45f * water.X;
                int kind = kindred > (river ? 1 : .90f - .12f * water.X) ? Snag : river ? Tamarisk : Creosote;
                float scale = kind == Snag ? .7f + .8f * size : (j == 0 ? .85f : .5f) + .55f * size;
                if (kind == Tamarisk) scale *= .82f + .25f * order;
                Stand(field, kind, p, new(look, scale, (float)cover, fade));
                // Sand and seed settle in the wind shadow of a large bush.
                for (int k = 0; scale > .85f && k < 3; k++)
                {
                    var q = p + Wind * _rng.RandfRange(.7f, 2.6f) * scale + Wind.Orthogonal() * _rng.Randfn(0, .55f);
                    var tuft = new Color(_rng.Randf(), _rng.RandfRange(.45f, .95f), .25f + .5f * (float)cover, _rng.Randf());
                    if (_rng.Randf() < .55f && Open(field, q)) Stand(field, Tuft, q, tuft);
                }
            }
        }
    }

    // Floods scour the lowest part of a stream bed, and riders follow it.
    private static bool Channel(TerrainField field, Vector2 p, double bed)
    {
        double banks = 0;
        for (int i = 0; i < 4; i++)
        {
            var side = p + Vector2.FromAngle(i * Mathf.Pi / 2) * 22;
            banks += .25 * field.Base(side.X, side.Y);
        }
        return bed < banks - .12;
    }

    private void Stand(TerrainField field, int kind, Vector2 p, Color look) =>
        _plants.Add(new(kind, new(p.X, (float)(field.Base(p.X, p.Y) + field.Surface(p.X, p.Y).X - .03), p.Y), look));

    public Godot.Collections.Array Inspect(TerrainField field, long seed, Vector2I key)
    {
        var rows = new Godot.Collections.Array();
        foreach (var p in Colony(field, seed, key))
            rows.Add(new Godot.Collections.Array { p.Kind, new Transform3D(Basis.Identity, p.Position), p.Appearance });
        return rows;
    }

    /// <summary>The far forms of one cell.</summary>
    private void Grow(TerrainField field, long seed, Vector2I key, PlantList into)
    {
        Survey(field, seed, key);
        foreach (var plant in _plants)
        {
            var look = plant.Appearance;
            int model = Model(plant);
            float tall = model < 2 ? .83f + .32f * look.R : 1;
            // Grass goes first and bushes last, each plant at its own distance.
            float far = plant.Kind switch
            {
                Tuft => 100 + 260 * look.A * look.A,
                Yucca => 190 + 260 * look.A,
                _ => 380 + 330 * look.A
            } * Mathf.Clamp(look.G, .7f, 1.1f);
            into.Add(Pose(plant, tall), Tint(plant, model), Form(model), 0, Models[model].Near, far);
        }
    }

    private static int Model(in Plant plant)
    {
        float pick = Mathf.PosMod(plant.Appearance.R * 17.3f, 1);
        return plant.Kind switch
        {
            Yucca => pick < .42f ? 1 : 9,
            Creosote => 2 + (int)(pick * 3),
            Snag => 5 + (int)(pick * 2),
            Tamarisk => 7 + (int)(pick * 2),
            _ => 0
        };
    }

    // The far form of each model in stand_forms.gdshaderinc.
    private static int Form(int model) => model < 2 ? 8 + model : DesertPlants.Form(Models[model].Name);

    private static Transform3D Pose(in Plant plant, float tall)
    {
        var look = plant.Appearance;
        return new(new Basis(Vector3.Up, look.R * 61).ScaledLocal(new(look.G, look.G * tall, look.G)), plant.Position);
    }

    // The far form is stored half dry. Match the colour that tussock.gdshader
    // gives this plant from its moisture.
    private static Color Tint(in Plant plant, int model)
    {
        var look = plant.Appearance;
        if (model > 1) return Colors.White * (.82f + .36f * look.A);
        float dry = Mathf.Clamp(.86f + .38f * look.A - .77f * look.B, 0, 1), stored = .5f;
        Color green = new(.096f, .095f, .027f), straw = new(.54f, .329f, .108f);
        if (plant.Kind == Yucca) (green, straw, dry, stored) = (new(.10f, .14f, .055f), new(.39f, .27f, .094f), dry * .58f, stored * .58f);
        return green.Lerp(straw, dry) / green.Lerp(straw, stored);
    }

    /// <summary>List the plants around an eye that need a full mesh.</summary>
    internal void Draw(TerrainField field, long seed, Vector2 eye, PlantList[] near)
    {
        const float slack = Undergrowth.STEP * .75f + 7;
        var low = (Vector2I)((eye - Vector2.One * (36 + slack)) / Cell).Floor();
        var high = (Vector2I)((eye + Vector2.One * (36 + slack)) / Cell).Floor();
        for (int z = low.Y; z <= high.Y; z++)
            for (int x = low.X; x <= high.X; x++)
                foreach (var plant in Colony(field, seed, new(x, z)))
                {
                    int model = Model(plant);
                    float limit = Models[model].Near + slack;
                    if (eye.DistanceSquaredTo(new(plant.Position.X, plant.Position.Z)) > limit * limit) continue;
                    var look = plant.Appearance;
                    if (model > 1) near[model].Add(Pose(plant, 1), Tint(plant, model), 0, 0, 0, 0);
                    else near[model].Add(new(Basis.Identity, plant.Position), Colors.White, look.R, look.G, look.B, look.A);
                }
    }
}
