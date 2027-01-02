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
    private const int Cell = 24, MaxCells = 512;
    private static readonly Vector2 Wind = new((float)StormFront.X, (float)StormFront.Z);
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
    internal PlantBlocks Woods(Sand world) => _woods ??= new(CoastalForest.Size, 8, 2300, 0, 1, true, (key, into) => ForestView.Grow(key, world.soil.Rubble, into));
    internal PlantBlocks Groves(Sand world) => _groves ??= new(Horizon.Cell, 4, 2100, 0, 10, true, (key, into) => Horizon.Grow(world, key, true, into));
    internal PlantBlocks Bushes(Sand world) => _bushes ??= new(Horizon.Cell, 2, 600, 0, 10, false, (key, into) => Horizon.Grow(world, key, false, into));

    /// <summary>Where a tree has broken or grown back, each time that one did.</summary>
    internal List<Vector2> Felled { get; } = [];

    /// <summary>A tree of the woods or something at a site is not there any more, or is there again.</summary>
    internal void Renew(Vector2 at, bool wild)
    {
        Felled.Add(at);
        if (wild) _woods?.Renew(at);
        else
        {
            _groves?.Renew(at);
            _bushes?.Renew(at);
        }
    }

    public void Clear()
    {
        _colonies.Clear();
        Banks.Reset();
        Horizon.Clear();
        _order.Clear();
        _dry = _bank = _woods = _groves = _bushes = null;
    }

    // Dry ground with room for roots: no water, traffic, salt or bare rock.
    private static bool Open(Vector2 p) => Island.Height(p.X, p.Y) is > 2.4 and var h && h > Island.Standing(p.X, p.Y) + .4
        && Island.Wear(p.X, p.Y) < .12 && Island.Share(p.X, p.Y, Soil.Salt) < .2 && !Groundwork.Covered(p.X, p.Y, 1);

    // How well plants of open country do: poorly on loose dunes, and never in the
    // shade of the woods or on young lava.
    private static double Hold(Vector2 p) => Island.Share(p.X, p.Y, Soil.Sand) * (1 - .9 * Smooth(.8, 3, Island.Loose(p.X, p.Y)))
        + .9 * Island.Share(p.X, p.Y, Soil.Turf) + .75 * Island.Share(p.X, p.Y, Soil.Gravel)
        + .4 * Island.Share(p.X, p.Y, Soil.Sandstone);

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
        for (int i = 0; i < 3; ++i)
        {
            var p = ((Vector2)key + new Vector2(_rng.Randf(), _rng.Randf())) * Cell;
            if (!Open(p)) continue;
            double h = field.Base(p.X, p.Y), hold = Hold(p);
            if (hold < .05) continue;
            var ahead = p + Wind * 12;
            var back = p - Wind * 12;
            double h1 = field.Base(ahead.X, ahead.Y), h2 = field.Base(back.X, back.Y);
            double high = field.Base(p.X + 9.0, p.Y) - field.Base(p.X - 9.0, p.Y);
            double grade = new Vector2((float)(high / 18), (float)((h1 - h2) / 24)).Length();
            double basin = Smooth(-1.3, 3.6, (h2 + h1) * .5 - h), lee = Smooth(-.1, 4, h2 - h);
            double moisture = Clamp(.17 + .47 * basin + .3 * lee + .5 * Island.Growth(p.X, p.Y) + .4 * Island.Moisture(p.X, p.Y), 0, 1);
            double cover = moisture * hold * (1 - Smooth(.16, .44, grade));
            if (_rng.Randf() > cover) continue;
            var tangent = new Vector2((float)(h2 - h1), (float)high).Normalized();
            var line = Wind.Lerp(Wind.Dot(tangent) > 0 ? tangent : -tangent, .48f).Normalized();
            int count = _rng.RandiRange(3, 7 + (int)(cover * 6));
            for (int j = 0; j < count; ++j)
            {
                bool woody = j == 0 || _rng.Randf() < .11;
                var offset = line * _rng.Randfn(1.1f, 3.8f) + line.Orthogonal() * _rng.Randfn(0, 1.69f);
                var q = p + offset;
                if (!Open(q)) continue;
                double bed = field.Base(q.X, q.Y);
                if (Abs(h - bed) > .43 * offset.Length() + .12) continue;
                bed += field.Lift(q.X, q.Y);
                double size = _rng.RandfRange(.48f, 1.32f) * (.6 + .6 * moisture) * (1 - .48 * Smooth(2, 9, offset.Length()));
                if (woody) size *= _rng.RandfRange(.63f, 1.05f);
                var data = new Color(_rng.Randf(), (float)size, (float)moisture, _rng.Randf());
                _plants.Add(new Plant(woody ? 1 : 0, new Vector3(q.X, (float)(bed - .03), q.Y), data));
            }
        }
        Shrubs(field, key);
    }

    /// <summary>Open shrub land. Bushes stand in loose groups in hollows and
    /// wherever the survey lets things grow. Moving sand, salt, rock and steep faces
    /// stay bare.</summary>
    private void Shrubs(TerrainField field, Vector2I key)
    {
        var corner = (Vector2)(key * Cell);
        for (int group = 0; group < 3; group++)
        {
            var center = corner + new Vector2(_rng.Randf(), _rng.Randf()) * Cell;
            float pick = _rng.Randf(), order = _rng.Randf();
            int count = 2 + (int)(_rng.Randf() * 5);
            double hold = Hold(center), growth = Island.Growth(center.X, center.Y);
            if (hold < .05) continue;
            double h = field.Base(center.X, center.Y), ring = 0;
            for (int i = 0; i < 4; i++)
            {
                var side = center + Vector2.FromAngle(i * Mathf.Pi / 2) * 34;
                ring += .25 * field.Base(side.X, side.Y);
            }
            double hollow = Smooth(.2, 3.4, ring - h), patch = Smooth(.38, .70, .65 * CoastalForest.Noise(center.X * .0071f, center.Y * .0063f, 911)
                + .35 * CoastalForest.Noise(center.X * .031f, center.Y * .027f, 477));
            double cover = hold * (1 - (1 - patch * (.16 + .55 * hollow)) * (1 - .5 * growth));
            if (pick > cover) continue;
            for (int j = 0; j < count; j++)
            {
                // The first and largest bush holds the middle. Later ones need room.
                float a = _rng.Randf() * Mathf.Tau, size = _rng.Randf(), look = _rng.Randf(), fade = _rng.Randf(), kindred = _rng.Randf();
                var p = center + Vector2.FromAngle(a) * (j == 0 ? 0 : 1.8f + 2.3f * j * (.5f + .5f * size));
                if (!Open(p)) continue;
                double bed = field.Base(p.X, p.Y);
                double slope = Max(Abs(field.Base(p.X + 2, p.Y) - bed), Abs(field.Base(p.X, p.Y + 2) - bed)) / 2;
                if (slope > .42) continue;
                int kind = kindred > .9f ? Snag : kindred < .6f * growth ? Tamarisk : Creosote;
                float scale = kind == Snag ? .7f + .8f * size : (j == 0 ? .85f : .5f) + .55f * size;
                if (kind == Tamarisk) scale *= .82f + .25f * order;
                Stand(field, kind, p, new(look, scale, (float)cover, fade));
                // Sand and seed settle in the wind shadow of a large bush.
                for (int k = 0; scale > .85f && k < 3; k++)
                {
                    var q = p + Wind * _rng.RandfRange(.7f, 2.6f) * scale + Wind.Orthogonal() * _rng.Randfn(0, .55f);
                    var tuft = new Color(_rng.Randf(), _rng.RandfRange(.45f, .95f), .25f + .5f * (float)cover, _rng.Randf());
                    if (_rng.Randf() < .55f && Open(q)) Stand(field, Tuft, q, tuft);
                }
            }
        }
    }

    private void Stand(TerrainField field, int kind, Vector2 p, Color look)
    {
        if (Groundwork.Covered(p.X, p.Y, .3f)) return;
        _plants.Add(new(kind, new(p.X, (float)(field.Base(p.X, p.Y) + field.Lift(p.X, p.Y) - .03), p.Y), look));
    }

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
