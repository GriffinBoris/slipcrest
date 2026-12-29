#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class Undergrowth : RefCounted
{
    // Dry bunchgrass grows in irregular colonies in sheltered low ground.
    // Sample shelter once per colony as cells stream, not for each blade vertex.
    // Both cameras use the same seed and sample the same undeformed bed.
    // Plants within 40 m of the camera's cell use the fine mesh. Farther ones
    // and every shadow use a light mesh with the same outline.
    private static readonly ArrayMesh[] Tussock = new ArrayMesh[2], Scrub = new ArrayMesh[2];
    public bool reduced = false;
    public bool last_reduced = false;
    // Each clump contains a fan of folded yucca blades, silver leaves on woody
    // stems and an occasional flower spike. The shader varies the colony mix.
    public const double CELL = 24.0;
    public Vector2I center = new Vector2I(99999, 99999);
    public GArray batches = new GArray();
    private readonly MultiMesh[] _near = new MultiMesh[2], _shade = new MultiMesh[2], _far = new MultiMesh[2];
    public long terrain_id = -1;
    public bool surveyed = false;

    public static ArrayMesh foliage(bool fine)
    {
        ref var tussock = ref Tussock[fine ? 1 : 0];
        if (tussock != null)
        {
            return tussock;
        }
        RandomNumberGenerator rng = new RandomNumberGenerator();
        rng.Seed = 375153;
        Vector3[] points = Array.Empty<Vector3>();
        Color[] colors = Array.Empty<Color>();
        int[] index = Array.Empty<int>();
        // A blade is an arched strip that narrows to a point.
        void Blade(Vector3 root, Vector3 reach, double tall, double droop, Vector3 width, float hue, float r)
        {
            int j = points.Length, spans = fine ? 3 : 2;
            for (int k = 0; k <= spans; k++)
            {
                float t = (float)k / spans;
                Vector3 at = root + reach * (.32f * t + .68f * t * t) + Vector3.Up * (float)(tall * (t - droop * t * t * t));
                Color tone = new Color(.13f + .87f * Mathf.Pow(t, .72f), hue, r);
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
            foreach (int k in fine ? new[] { 0, 1, 2, 2, 1, 3, 2, 3, 4, 4, 3, 5, 4, 5, 6 } : new[] { 0, 1, 2, 2, 1, 3, 2, 3, 4 })
            {
                Append(ref index, j + k);
            }
        }

        int blades = fine ? 46 : 26;
        float broad = fine ? 1 : 1.75f;
        for (int i = 0; i < blades; i++)
        {
            double a = i * 2.39996;
            Vector3 @out = new Vector3((float)Math.Cos(a), 0.0f, (float)Math.Sin(a));
            float r = Mathf.Sqrt(rng.Randf());
            Vector3 root = @out * r * .115f - Vector3.Up * .055f;
            double tall = rng.RandfRange(.40f, .86f) * (1.0 - .36 * r);
            Vector3 side = @out.Cross(Vector3.Up);
            Vector3 reach = @out * (.05f + r * .47f) + side * rng.RandfRange(-.12f, .12f);
            Blade(root, reach, tall, .10 + .34 * r, side * rng.RandfRange(.0055f, .0125f) * broad, rng.Randf(), r);
        }

        // A few flowering culms stand clear of the leaves and carry seed.
        for (int i = 0; i < (fine ? 7 : 3); i++)
        {
            float a = i * 2.39996f + .8f;
            Vector3 @out = new Vector3(Mathf.Cos(a), 0, Mathf.Sin(a)), side = @out.Cross(Vector3.Up);
            float tall = rng.RandfRange(.82f, 1.12f), lean = rng.RandfRange(.08f, .30f);
            Vector3 root = @out * .04f - Vector3.Up * .05f;
            Blade(root, @out * lean, tall, .06, side * .0034f * broad, .85f, .3f);
            for (int k = 0; k < (fine ? 5 : 0); k++)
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
        tussock = new ArrayMesh();
        tussock.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, mesh_arrays);
        return tussock;
    }

    private MultiMesh Cluster(Node3D parent, int layer, Aabb bounds, ShaderMaterial material, ArrayMesh mesh, int capacity, GeometryInstance3D.ShadowCastingSetting shadow)
    {
        var plants = new MultiMesh
        {
            TransformFormat = MultiMesh.TransformFormatEnum.Transform3D,
            Mesh = mesh,
            UseCustomData = true,
            InstanceCount = capacity,
            VisibleInstanceCount = 0
        };
        parent.AddChild(new MultiMeshInstance3D
        {
            Layers = (uint)layer,
            TopLevel = true,
            CustomAabb = new Aabb(new Vector3(-26000.0f, bounds.Position.Y, -26000.0f), new Vector3(52000.0f, bounds.Size.Y, 52000.0f)),
            Multimesh = plants,
            MaterialOverride = material,
            CastShadow = shadow
        });
        batches.Add(plants);
        return plants;
    }

    public static ArrayMesh brush(bool fine)
    {
        ref var scrub = ref Scrub[fine ? 1 : 0];
        if (scrub != null)
        {
            return scrub;
        }
        RandomNumberGenerator rng = new RandomNumberGenerator();
        rng.Seed = 781530;
        SurfaceTool st = new SurfaceTool();
        st.Begin(Mesh.PrimitiveType.Triangles);
        // Yucca: a dense rosette of stiff folded swords over a skirt of dead ones.
        int swords = fine ? 44 : 24;
        float broad = fine ? 1 : 1.5f;
        float[] span = fine ? [0, .16f, .62f, 1] : [0, .5f, 1], girth = fine ? [.62f, 1, .74f, 0] : [.8f, .86f, 0];
        for (int i = 0; i < swords; i++)
        {
            float a = i * 2.39996f, rank = (i + .5f) / swords;
            Vector3 @out = new Vector3(Mathf.Cos(a), 0, Mathf.Sin(a)), side = @out.Cross(Vector3.Up);
            bool dead = rank > .84f;
            float pitch = Mathf.Lerp(1.42f, dead ? -.10f : .22f, Mathf.Pow(rank, .82f)) + rng.RandfRange(-.09f, .09f);
            float length = rng.RandfRange(.88f, 1.18f) * (dead ? .74f : 1.16f - .24f * rank);
            Vector3 root = @out * (.03f + .10f * rank) + Vector3.Up * (.10f - .13f * rank);
            Vector3 along = @out * Mathf.Cos(pitch) + Vector3.Up * Mathf.Sin(pitch);
            Vector3 lift = Vector3.Up.Slide(along).Normalized();
            float wide = rng.RandfRange(.026f, .039f) * broad, hue = dead ? 1 : rng.Randf() * .62f;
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
                        float light = Mathf.Clamp((.26f + .90f * Mathf.Pow(t, .6f)) * keel * (1 + sign * .10f) * (dead ? .86f : 1), .08f, 1.15f);
                        st.SetColor(new Color(light, hue, .1f));
                        st.AddVertex(v);
                    }
                }
        }

        // Sage: woody stems with paired silver leaves, and one flower spike.
        for (int i = 0; i < 11; i++)
        {
            float phi = i * 2.39996f;
            Vector3 @out = new Vector3(Mathf.Cos(phi), 0, Mathf.Sin(phi)), right = @out.Cross(Vector3.Up);
            Vector3 start = Vector3.Down * .08f, end = Vector3.Up * rng.RandfRange(.38f, .92f) + @out * rng.RandfRange(.30f, .70f);
            if (i == 0) end = new Vector3(.14f, 1.73f, -.04f);
            Vector3 bow = @out * (i == 0 ? .02f : .10f);
            Vector3 At(float t) => start.Lerp(end, t) + bow * (4 * t * (1 - t));
            for (int k = 0; k < 2; k++)
            {
                float t = k * .5f, w0 = .017f * (1 - t), w1 = .017f * (.5f - t);
                st.SetColor(new Color(.36f + .2f * k, .14f, .55f));
                foreach (Vector3 v in new[] { At(t) - right * w0, At(t + .5f) - right * w1, At(t) + right * w0, At(t) + right * w0, At(t + .5f) - right * w1, At(t + .5f) + right * w1 }) st.AddVertex(v);
            }

            int whorls = (i == 0 ? 13 : 9) / (fine ? 1 : 2);
            for (int j = 0; j < whorls; j++)
            {
                float step = fine ? j : 2 * j + .5f, t = i == 0 ? .70f + .024f * step : .30f + .082f * step, turn = j * 1.9f + phi;
                Vector3 at = At(t), petal = right * Mathf.Cos(turn) + @out * Mathf.Sin(turn);
                float size = broad * (i == 0 ? .085f * (1.1f - .055f * step) : rng.RandfRange(.10f, .155f) * (1.12f - .5f * t));
                foreach (float sign in new[] { -1f, 1f })
                {
                    Vector3 leaf = (petal * sign + Vector3.Up * .62f) * size, half = petal.Cross(Vector3.Up) * size * .27f;
                    float light = .44f + .48f * t + sign * .05f;
                    float hue = rng.Randf();
                    foreach (var (v, tone) in new[] { (at, .62f), (at + leaf * .52f + half, .95f), (at + leaf, 1.08f), (at, .62f), (at + leaf, 1.08f), (at + leaf * .52f - half, .84f) })
                    {
                        st.SetColor(new Color(light * tone, hue, i == 0 ? .97f : .74f));
                        st.AddVertex(v);
                    }
                }
            }
        }

        scrub = st.Commit();
        return scrub;
    }

    public void setup(int layer, Aabb bounds, ShaderMaterial grass, ShaderMaterial brush_mat, Node3D parent)
    {
        for (int kind = 0; kind < 2; kind++)
        {
            var material = kind == 0 ? grass : brush_mat;
            material.Shader = GD.Load<Shader>("res://shaders/tussock.gdshader");
            material.SetShaderParameter("shrubs", kind == 1);
            ArrayMesh fine = kind == 0 ? foliage(true) : brush(true), light = kind == 0 ? foliage(false) : brush(false);
            int close = kind == 0 ? 320 : 128, wide = kind == 0 ? 960 : 384;
            _near[kind] = Cluster(parent, layer, bounds, material, fine, close, GeometryInstance3D.ShadowCastingSetting.Off);
            _shade[kind] = Cluster(parent, layer, bounds, material, light, close, GeometryInstance3D.ShadowCastingSetting.ShadowsOnly);
            _far[kind] = Cluster(parent, layer, bounds, material, light, wide, GeometryInstance3D.ShadowCastingSetting.On);
        }
    }

    public static GArray colony(Sand world, Vector2I key)
    {
        return world.vegetation.Inspect(world.field, world.world_seed, key);
    }

    public void sync(Sand world, Vector2 eye, bool reset)
    {
        Vector2I key = (Vector2I)(eye / (float)CELL).Floor();
        if (!reset && (long)world.GetInstanceId() == terrain_id && surveyed == (world.haul != null) && key == center && reduced == last_reduced)
        {
            return;
        }
        terrain_id = (long)world.GetInstanceId();
        surveyed = world.haul != null;
        last_reduced = reduced;
        center = key;
        world.vegetation.Draw(world.field, world.world_seed, key, reduced, _near, _shade, _far);
    }
}
