#nullable disable
using Godot;
using Slipcrest.Rendering.Terrain;
using Slipcrest.World;
using GArray = Godot.Collections.Array;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class Undergrowth : RefCounted
{
    // Dry bunchgrass grows in irregular colonies in sheltered low ground.
    // Sample shelter once per colony as cells stream, not for each blade vertex.
    // Both cameras use the same seed and sample the same undeformed bed. Near
    // plants are full meshes. Their far forms, and those of the coastal plants
    // and trees, come from the shared squares in VegetationWorld.
    private static ArrayMesh Tussock, Scrub;
    public const float STEP = 9;
    // The distance scale of the far forms at the lighter quality.
    private const float LeanReach = .6f, ShadowReach = 105;
    public bool reduced = false;
    public bool last_reduced = false;
    public Vector2I center = new Vector2I(99999, 99999);
    public GArray batches = new GArray();
    private readonly PlantList[] _lists = Array.ConvertAll(VegetationWorld.Models, _ => new PlantList());
    private readonly MultiMesh[] _near = new MultiMesh[VegetationWorld.Models.Length];
    private readonly ShaderMaterial _far = PlantBlocks.Material("scrub"), _trees = PlantBlocks.Material("trees"), _treeShade = PlantBlocks.Material("trees", true);
    // The meshes of landmark plants belong to the world, so they hand over at the
    // same distance for every camera and quality.
    private readonly ShaderMaterial _landmarks = PlantBlocks.Material("trees"), _landmarkShade = PlantBlocks.Material("trees", true), _bushes = PlantBlocks.Material("scrub");
    private PlantView _dry, _bank, _woods, _woodShade, _groves, _groveShade, _brush;
    internal PlantPreview? Preview;
    /// <summary>What tires ride down, besides the tussocks. These need the tracks of the ground.</summary>
    internal readonly List<ShaderMaterial> Ridden = [];
    public long terrain_id = -1;

    // Bunchgrass and yucca are solid blades. The shader varies their height and
    // colour, and a tire can press them flat.
    public static ArrayMesh foliage()
    {
        if (Tussock != null)
        {
            return Tussock;
        }
        RandomNumberGenerator rng = new RandomNumberGenerator();
        rng.Seed = 375153;
        Vector3[] points = Array.Empty<Vector3>();
        Color[] colors = Array.Empty<Color>();
        int[] index = Array.Empty<int>();
        // A blade is an arched strip that narrows to a point.
        void Blade(Vector3 root, Vector3 reach, double tall, double droop, Vector3 width, float hue, float r)
        {
            int j = points.Length, spans = 3;
            for (int k = 0; k <= spans; k++)
            {
                float t = (float)k / spans;
                Vector3 at = root + reach * (.32f * t + .68f * t * t) + Vector3.Up * (float)(tall * (t - droop * t * t * t));
                Color tone = new Color((.10f + .92f * Mathf.Pow(t, .80f)) * (.82f + .36f * hue), hue, r);
                if (k == spans)
                {
                    AppendRange(ref points, new Vector3[] { at });
                    Append(ref colors, tone);
                    break;
                }
                Vector3 half = width * (1 - .99f * t * t);
                AppendRange(ref points, new Vector3[] { at - half, at + half });
                Append(ref colors, tone);
                Append(ref colors, new Color(tone.R * .84f, hue, r));
            }
            foreach (int k in new[] { 0, 1, 2, 2, 1, 3, 2, 3, 4, 4, 3, 5, 4, 5, 6 })
            {
                Append(ref index, j + k);
            }
        }

        // Short dead blades mat the foot and lean outwards. Green ones stand
        // above them, each with its own bend.
        for (int i = 0; i < 124; i++)
        {
            double a = i * 2.39996 + rng.RandfRange(-.3f, .3f);
            Vector3 @out = new Vector3((float)Math.Cos(a), 0.0f, (float)Math.Sin(a));
            float r = Mathf.Sqrt(rng.Randf());
            bool thatch = i % 3 == 0;
            Vector3 root = @out * r * (thatch ? .16f : .105f) - Vector3.Up * .055f;
            double tall = thatch ? rng.RandfRange(.14f, .38f) : rng.RandfRange(.36f, .90f) * (1.0 - .36 * r);
            Vector3 side = @out.Cross(Vector3.Up);
            Vector3 reach = @out * (thatch ? .10f + r * .34f : .05f + r * .50f) * rng.RandfRange(.7f, 1.3f) + side * rng.RandfRange(-.14f, .14f);
            Blade(root, reach, tall, .08 + .38 * r, side.Rotated(Vector3.Up, rng.RandfRange(-.9f, .9f)) * rng.RandfRange(.0026f, .0062f), thatch ? rng.RandfRange(.75f, 1.0f) : rng.Randf() * .8f, r);
        }

        // A few flowering culms stand clear of the leaves and carry seed.
        for (int i = 0; i < 7; i++)
        {
            float a = i * 2.39996f + .8f;
            Vector3 @out = new Vector3(Mathf.Cos(a), 0, Mathf.Sin(a)), side = @out.Cross(Vector3.Up);
            float tall = rng.RandfRange(.82f, 1.12f), lean = rng.RandfRange(.08f, .30f);
            Vector3 root = @out * .04f - Vector3.Up * .05f;
            Blade(root, @out * lean, tall, .06, side * .0022f, .85f, .3f);
            for (int k = 0; k < 5; k++)
            {
                float t = .74f + .065f * k;
                Vector3 at = root + @out * lean * (.32f * t + .68f * t * t) + Vector3.Up * tall * (t - .06f * t * t * t);
                Vector3 husk = side * (k % 2 == 0 ? .021f : -.021f) + Vector3.Up * .052f;
                int j = points.Length;
                AppendRange(ref points, new Vector3[] { at, at + husk * .55f + @out * .011f, at + husk });
                foreach (float light in new[] { .72f, 1.05f, 1.12f }) Append(ref colors, new Color(light, 1, .3f));
                foreach (int n in new[] { 0, 1, 2 }) Append(ref index, j + n);
            }
        }

        GArray mesh_arrays = new GArray();
        mesh_arrays.Resize((int)Mesh.ArrayType.Max);
        mesh_arrays[(int)Mesh.ArrayType.Vertex] = points;
        mesh_arrays[(int)Mesh.ArrayType.Color] = colors;
        mesh_arrays[(int)Mesh.ArrayType.Index] = index;
        Tussock = new ArrayMesh();
        Tussock.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, mesh_arrays);
        return Tussock;
    }

    public static ArrayMesh brush()
    {
        if (Scrub != null)
        {
            return Scrub;
        }
        RandomNumberGenerator rng = new RandomNumberGenerator();
        rng.Seed = 781530;
        SurfaceTool st = new SurfaceTool();
        st.Begin(Mesh.PrimitiveType.Triangles);
        // Yucca: a dense rosette of stiff folded swords over a skirt of dead ones.
        const int swords = 88;
        float[] span = [0, .16f, .62f, 1], girth = [.62f, 1, .74f, 0];
        for (int i = 0; i < swords; i++)
        {
            float a = i * 2.39996f, rank = (i + .5f) / swords;
            Vector3 @out = new Vector3(Mathf.Cos(a), 0, Mathf.Sin(a)), side = @out.Cross(Vector3.Up);
            bool dead = rank > .74f;
            float pitch = Mathf.Lerp(1.42f, dead ? -.10f : .22f, Mathf.Pow(rank, .82f)) + rng.RandfRange(-.09f, .09f);
            float length = rng.RandfRange(.88f, 1.18f) * (dead ? .74f : 1.16f - .24f * rank);
            Vector3 root = @out * (.03f + .10f * rank) + Vector3.Up * (.10f - .13f * rank);
            Vector3 along = @out * Mathf.Cos(pitch) + Vector3.Up * Mathf.Sin(pitch);
            Vector3 lift = Vector3.Up.Slide(along).Normalized();
            float wide = rng.RandfRange(.013f, .022f), hue = dead ? 1 : rng.Randf() * .62f;
            float sag = dead ? .16f : .05f * rank;
            // The keel is the darker fold. Each half of the sword sees its own light.
            Vector3 At(float t) => root + along * length * t - Vector3.Up * sag * t * t;
            foreach (float sign in new[] { -1f, 1f })
                for (int k = 0; k + 1 < span.Length; k++)
                {
                    Vector3 k0 = At(span[k]), k1 = At(span[k + 1]);
                    Vector3 e0 = k0 + (side * sign + lift * .46f) * wide * girth[k], e1 = k1 + (side * sign + lift * .46f) * wide * girth[k + 1];
                    foreach (var (v, t, keel) in new[] { (k0, span[k], .80f), (e0, span[k], 1f), (k1, span[k + 1], .84f), (k1, span[k + 1], .84f), (e0, span[k], 1f), (e1, span[k + 1], 1f) })
                    {
                        float light = Mathf.Clamp((.13f + 1.0f * Mathf.Pow(t, .7f)) * keel * (1 + sign * .16f) * (dead ? .80f : 1), .08f, 1.15f);
                        st.SetColor(new Color(light, hue, .1f));
                        st.AddVertex(v);
                    }
                }
        }

        // One stalk of pale bells stands over some of the plants.
        for (int j = -6; j < 46; j++)
        {
            float t = Mathf.Max(0, j / 46f), turn = j * 2.39996f;
            Vector3 lean = new Vector3(.10f, 0, -.05f) * t * t, at = lean + Vector3.Up * (1.05f + .95f * t);
            Vector3 @out = new Vector3(Mathf.Cos(turn), 0, Mathf.Sin(turn)), side = @out.Cross(Vector3.Up);
            if (j < 0)
            {
                // Six narrow faces carry the stalk from the heart to the bells.
                @out = Vector3.Right.Rotated(Vector3.Up, j * Mathf.Tau / 6);
                Vector3 next = Vector3.Right.Rotated(Vector3.Up, (j + 1) * Mathf.Tau / 6);
                Vector3 top = new Vector3(.10f, 2.0f, -.05f);
                foreach (var (v, tone) in new[] { (@out * .017f, .2f), (next * .017f, .2f), (top, .5f) })
                {
                    st.SetColor(new Color(tone, .1f, .95f));
                    st.AddVertex(v);
                }
                continue;
            }
            float size = .075f * (1.15f - .7f * t);
            Vector3 stem = at + @out * size * .9f, tip = stem + @out * size * .25f + Vector3.Down * size * .95f;
            foreach (float sign in new[] { -1f, 1f })
                foreach (var (v, tone) in new[] { (stem, .62f), (stem.Lerp(tip, .6f) + side * sign * size * .42f + @out * size * .1f, 1f), (tip, .85f) })
                {
                    st.SetColor(new Color(tone * (.86f + .14f * sign), .5f + .5f * (1 - t), .95f));
                    st.AddVertex(v);
                }
        }

        Scrub = st.Commit();
        return Scrub;
    }

    public void setup(int layer, ShaderMaterial grass, ShaderMaterial brush_mat, Node3D parent)
    {
        for (int kind = 0; kind < _near.Length; kind++)
        {
            var material = kind == 0 ? grass : kind == 1 ? brush_mat : null;
            if (material != null)
            {
                material.Shader = GD.Load<Shader>("res://shaders/tussock.gdshader");
                material.SetShaderParameter("shrubs", kind == 1);
            }
            var (name, near) = VegetationWorld.Models[kind];
            _near[kind] = PlantList.Batch(kind switch { 0 => foliage(), 1 => brush(), _ => Ride(DesertPlants.plant(name)) });
            var plants = new MultiMeshInstance3D
            {
                Layers = (uint)layer,
                TopLevel = true,
                Multimesh = _near[kind],
                MaterialOverride = material
            };
            plants.SetInstanceShaderParameter("limit", near);
            parent.AddChild(plants);
            batches.Add(_near[kind]);
        }
        _far.SetShaderParameter("trampled", true);
        Ridden.Add(_far);
        _dry = new(parent, (uint)layer, _far);
        _bank = new(parent, (uint)layer, _far);
        _woods = new(parent, (uint)layer, _trees);
        _woodShade = new(parent, (uint)layer, _treeShade, ShadowReach, true);
        _groves = new(parent, (uint)layer, _landmarks);
        _groveShade = new(parent, (uint)layer, _landmarkShade, ShadowReach, true);
        _brush = new(parent, (uint)layer, _bushes);
    }

    // Every camera has tracks of its own around it, so each needs its own materials.
    private ArrayMesh Ride(ArrayMesh shared)
    {
        var mesh = (ArrayMesh)shared.Duplicate();
        for (int i = 0; i < mesh.GetSurfaceCount(); i++)
        {
            var material = (ShaderMaterial)shared.SurfaceGetMaterial(i).Duplicate();
            material.SetShaderParameter("trampled", true);
            mesh.SurfaceSetMaterial(i, material);
            Ridden.Add(material);
        }
        return mesh;
    }

    public void sync(Sand world, Vector2 eye, bool reset)
    {
        var plants = world.vegetation;
        float reach = reduced ? LeanReach : 1;
        if (reduced != last_reduced)
        {
            foreach (var material in new[] { _far, _trees, _landmarks, _bushes }) material.SetShaderParameter("far_scale", reach);
            foreach (var material in new[] { _trees, _treeShade }) material.SetShaderParameter("nearness", reduced ? ForestView.LeanNear : 1);
        }
        _dry.Sync(plants.Dry(world), eye, reach, Preview);
        _bank.Sync(plants.Bank(world), eye, reach, Preview);
        _woods.Sync(plants.Woods(world), eye, reach, Preview);
        _woodShade.Sync(plants.Woods(world), eye, 1, Preview);
        _groves.Sync(plants.Groves(world), eye, reach, Preview);
        _groveShade.Sync(plants.Groves(world), eye, 1, Preview);
        _brush.Sync(plants.Bushes(world), eye, reach, Preview);
        Vector2I key = (Vector2I)(eye / STEP).Floor();
        if (!reset && (long)world.GetInstanceId() == terrain_id && key == center && reduced == last_reduced)
        {
            return;
        }
        terrain_id = (long)world.GetInstanceId();
        last_reduced = reduced;
        center = key;
        plants.Draw(world.field, world.world_seed, ((Vector2)key + Vector2.One * .5f) * STEP, _lists);
        for (int i = 0; i < _lists.Length; i++) _lists[i].Commit(_near[i]);
    }
}
