#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class Gravel : RefCounted
{
    // A chipped, half-buried stone with a broad crown. Instancing reuses the
    // same 13 vertices for individual coarse grains and angular pieces of crust.
    public static ArrayMesh shard = default;
    public static MultiMesh scatter_mesh = default;
    public const int OUTER = 45;
    public const int INNER = 95;
    // Few, large stones on a grid three times as wide.
    public const int WIDE = 45;

    public static ArrayMesh stone()
    {
        if (shard != null)
        {
            return shard;
        }
        Vector3[] vertices = new Vector3[] { new Vector3(.14f, .72f, -.19f) };
        Vector3[] normals = new Vector3[] { Vector3.Up };
        int[] index = Array.Empty<int>();
        for (int i = 0; i < 6; i++)
        {
            double angle = Math.Tau * i / 6.0;
            Vector3 axis = new Vector3((float)Math.Cos(angle), 0.0f, (float)Math.Sin(angle));
            Append(ref vertices, axis * (float)(i % 2 != 0 ? .65 : .82) + Vector3.Up * (float)(.46 - .053 * i));
            Append(ref vertices, axis * (float)(i % 2 != 0 ? 1.0 : .94) - Vector3.Up * .83f);
            Append(ref normals, (axis + Vector3.Up).Normalized());
            Append(ref normals, axis);
            int j = 2 * i + 1;
            int k = 2 * ((i + 1) % 6) + 1;
            AppendRange(ref index, new int[] { 0, j, k, j, j + 1, k, k, j + 1, k + 1 });
        }
        GArray data = new GArray();
        data.Resize((int)Mesh.ArrayType.Max);
        data[(int)Mesh.ArrayType.Vertex] = vertices;
        data[(int)Mesh.ArrayType.Normal] = normals;
        data[(int)Mesh.ArrayType.Index] = index;
        shard = new ArrayMesh();
        shard.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, data);
        return shard;
    }

    // Both views sample the same cells. A stone can shift by less than one
    // grid step on each axis relative to the rider. Omit corners that cannot
    // reach the shader's fade radius even with that entire displacement.
    public static MultiMesh cells()
    {
        if (scatter_mesh != null)
        {
            return scatter_mesh;
        }
        var offsets = new List<Color>(OUTER * OUTER + INNER * INNER + WIDE * WIDE);
        foreach (var (width, set) in new[] { (OUTER, 0), (INNER, 1), (WIDE, 2) })
        {
            int half = width / 2;
            for (int z = -half; z < half + 1; z++)
            {
                for (int x = -half; x < half + 1; x++)
                {
                    Vector2 nearest = new Vector2(Math.Max(0, Math.Abs(x) - 1), Math.Max(0, Math.Abs(z) - 1));
                    if (nearest.LengthSquared() < .46 * .46 * width * width)
                    {
                        offsets.Add(new Color(x, z, width, set));
                    }
                }
            }
        }
        scatter_mesh = new MultiMesh();
        scatter_mesh.TransformFormat = MultiMesh.TransformFormatEnum.Transform3D;
        scatter_mesh.UseCustomData = true;
        scatter_mesh.Mesh = stone();
        scatter_mesh.InstanceCount = offsets.Count;
        for (int i = 0; i < offsets.Count; i++)
        {
            scatter_mesh.SetInstanceTransform(i, Transform3D.Identity);
            scatter_mesh.SetInstanceCustomData(i, offsets[i]);
        }
        return scatter_mesh;
    }

    public static MultiMeshInstance3D scatter(int layer, Aabb bounds, ShaderMaterial material)
    {
        MultiMeshInstance3D area = new MultiMeshInstance3D();
        area.Layers = (uint)layer;
        area.CastShadow = GeometryInstance3D.ShadowCastingSetting.Off;
        area.CustomAabb = bounds;
        area.Multimesh = cells();
        material.Shader = GD.Load<Shader>("res://shaders/gravel.gdshader");
        GroundMaterial.Rock(material);
        GroundMaterial.Lumps(material);
        area.MaterialOverride = material;
        return area;
    }
}
