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
    public static ArrayMesh tussock = default;
    public bool reduced = false;
    public bool last_reduced = false;
    // Each clump contains a fan of folded yucca blades, silver leaves on woody
    // stems and an occasional flower spike. The shader varies the colony mix.
    public static ArrayMesh scrub = default;
    public const double CELL = 24.0;
    public Vector2I center = new Vector2I(99999, 99999);
    public GArray batches = new GArray();
    public long terrain_id = -1;
    public bool surveyed = false;

    public static ArrayMesh foliage()
    {
        if (tussock != null)
        {
            return tussock;
        }
        RandomNumberGenerator rng = new RandomNumberGenerator();
        rng.Seed = 375153;
        Vector3[] points = Array.Empty<Vector3>();
        Color[] colors = Array.Empty<Color>();
        int[] index = Array.Empty<int>();
        for (int i = 0; i < 39; i++)
        {
            double a = i * 2.39996;
            Vector3 @out = new Vector3((float)Math.Cos(a), 0.0f, (float)Math.Sin(a));
            double r = Math.Sqrt(rng.Randf());
            Vector3 @base = @out * (float)r * .109f - Vector3.Up * .065f;
            double tall = rng.RandfRange(.42f, .91f) * (1.0 - .48 * r);
            Vector3 reach = @out * (float)(.04 + r * .423);
            Vector3 high = Vector3.Up * (float)tall;
            Vector3 tip = @base + reach + high * (float)(1.0 - .43 * r * r);
            Vector3 mid = @base + .31f * reach + high * .612f;
            Vector3 width = @out.Cross(Vector3.Up) * rng.RandfRange(.009f, .027f);
            int j = points.Length;
            AppendRange(ref points, new Vector3[] { @base - width, @base + width, mid - width * .76f, mid + width * .76f, tip });
            float hue = rng.Randf();
            // Linear vertex channels encode root occlusion and dry straw colour.
            foreach (double light in new double[] { .14, .19, .78, .64, 1.0 })
            {
                Append(ref colors, new Color((float)light, hue, (float)r));
            }
            foreach (int k in new int[] { 0, 1, 2, 2, 1, 3, 2, 3, 4 })
            {
                Append(ref index, j + k);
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

    public static MultiMeshInstance3D cluster(int layer, Aabb bounds, ShaderMaterial material) => cluster(layer, bounds, material, false);
    public static MultiMeshInstance3D cluster(int layer, Aabb bounds, ShaderMaterial material, bool shrubs)
    {
        MultiMeshInstance3D patch = new MultiMeshInstance3D();
        patch.Layers = (uint)layer;
        patch.TopLevel = true;
        patch.CustomAabb = new Aabb(new Vector3(-26000.0f, bounds.Position.Y, -26000.0f), new Vector3(52000.0f, bounds.Size.Y, 52000.0f));
        patch.Multimesh = new MultiMesh();
        patch.Multimesh.TransformFormat = MultiMesh.TransformFormatEnum.Transform3D;
        patch.Multimesh.Mesh = shrubs ? brush() : foliage();
        patch.Multimesh.UseCustomData = true;
        patch.Multimesh.InstanceCount = shrubs ? 384 : 960;
        patch.Multimesh.VisibleInstanceCount = 0;
        material.Shader = GD.Load<Shader>("res://shaders/tussock.gdshader");
        material.SetShaderParameter("shrubs", shrubs);
        patch.MaterialOverride = material;
        return patch;
    }

    public static ArrayMesh brush()
    {
        if (scrub != null)
        {
            return scrub;
        }
        RandomNumberGenerator rng = new RandomNumberGenerator();
        rng.Seed = 781530;
        SurfaceTool st = new SurfaceTool();
        st.Begin(Mesh.PrimitiveType.Triangles);
        for (int i = 0; i < 32; i++)
        {
            double a = i * 2.39996;
            Vector3 @out = new Vector3((float)Math.Cos(a), 0.0f, (float)Math.Sin(a));
            double lean = Math.Sqrt(rng.Randf());
            Vector3 root = @out * (float)lean * .13f - Vector3.Up * .06f;
            Vector3 blade = @out * (float)(.08 + .78 * lean) + Vector3.Up * (float)(1.35 - .92 * lean);
            Vector3 width = @out.Cross(Vector3.Up) * rng.RandfRange(.026f, .064f);
            Vector3 elbow = root + .51f * blade + Vector3.Up * .21f;
            Vector3 fold = elbow + @out * .035f;
            Vector3 tip = root + blade;
            float hue = rng.Randf();
            foreach (double sign_x in new double[] { -1.0, 1.0 })
            {
                foreach (Vector3 v in new Vector3[] { root, elbow + width * (float)sign_x, fold, fold, elbow + width * (float)sign_x, tip })
                {
                    double light = Math.Clamp(.32 + v.Y * .76 + sign_x * .085, .08, 1.0);
                    st.SetColor(new Color((float)light, hue, .1f));
                    st.AddVertex(v);
                }
            }
        }
        for (int i = 0; i < 10; i++)
        {
            double phi = i * 2.39996;
            Vector3 @out = new Vector3((float)Math.Cos(phi), 0.0f, (float)Math.Sin(phi));
            Vector3 start = Vector3.Down * .08f;
            Vector3 right = @out.Cross(Vector3.Up);
            Vector3 end = Vector3.Up * rng.RandfRange(.38f, .95f) + @out * rng.RandfRange(.33f, .71f);
            if (i == 0)
            {
                end = new Vector3(.14f, 1.73f, -.04f);
            }
            st.SetColor(new Color(.46f, .14f, .55f));
            foreach (Vector3 v in new Vector3[] { start - right * .05f, end, start + right * .05f })
            {
                st.AddVertex(v);
            }
            for (int j = 0; j < 10; j++)
            {
                Vector3 at = start.Lerp(end, (float)(.43 + .057 * j));
                Vector3 sprig = right * (float)(j % 2 != 0 ? .19 : -.19) + Vector3.Up * .10f;
                if (i == 0)
                {
                    at = start.Lerp(end, (float)(.75 + .024 * j));
                    sprig *= .48f;
                }
                Vector3 fan = @out * rng.RandfRange(.045f, .095f);
                st.SetColor(new Color((float)(.39 + .05 * j), rng.Randf(), (float)(i == 0 ? .97 : .74)));
                foreach (Vector3 v in new Vector3[] { at, at + sprig * .74f + fan, at + sprig, at, at + sprig, at + sprig * .64f - fan })
                {
                    st.AddVertex(v);
                }
            }
        }
        scrub = st.Commit();
        return scrub;
    }

    public void setup(int layer, Aabb bounds, ShaderMaterial grass, ShaderMaterial brush_mat, Node3D parent)
    {
        foreach (MultiMeshInstance3D node in new MultiMeshInstance3D[] { cluster(layer, bounds, grass), cluster(layer, bounds, brush_mat, true) })
        {
            parent.AddChild(node);
            batches.Add(node.Multimesh);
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
        world.vegetation.Draw(world.field, world.world_seed, key, reduced, batches[0].As<MultiMesh>(), batches[1].As<MultiMesh>());
    }
}
