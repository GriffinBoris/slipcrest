using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Weather;

namespace Slipcrest.World;

/// <summary>The thin muddy falls that come over the rims of the canyons while it pours. All of them
/// are one mesh, and rim_falls.gdshader lets each run by the rain that its own rock has had.</summary>
internal sealed partial class RimFalls : MeshInstance3D
{
    private const int Across = 6;
    private const float Step = .06f, Gravity = 9.81f;

    public override void _Ready()
    {
        var points = new List<Vector3>();
        var normals = new List<Vector3>();
        var places = new List<Vector2>();
        var kinds = new List<Vector2>();
        var tones = new List<Color>();
        var corners = new List<int>();
        for (int i = 0; i < Floods.Rims.Length; i++)
        {
            ref readonly var rim = ref Floods.Rims[i];
            var course = Course(rim);
            float half = .35f + 1.5f * Mathf.Sqrt(Mathf.Min(1, rim.Area / 12000)), time = 0;
            for (int k = 0; k < course.Count; k++)
            {
                var on = course[Math.Min(k + 1, course.Count - 1)].At - course[Math.Max(k - 1, 0)].At;
                var side = new Vector3(-on.Z, 0, on.X).Normalized();
                var (at, free) = course[k];
                for (int j = 0; j <= Across; j++)
                {
                    float aside = 2f * j / Across - 1;
                    if (j < Across && k + 1 < course.Count)
                    {
                        int a = points.Count, b = a + Across + 1;
                        corners.AddRange([a, b, a + 1, a + 1, b, b + 1]);
                    }
                    // It drapes over the rock that it touches.
                    var point = at + side * (aside * half);
                    points.Add(free ? point : point with { Y = Mathf.Clamp(Bed(point), at.Y - half, at.Y + half) });
                    normals.Add(side.Cross(on).Normalized());
                    places.Add(new(aside, time));
                    kinds.Add(new(i, (float)k / (course.Count - 1)));
                    tones.Add(new(on.Length() / (2 * Step) / 32, 0, 0));
                }
                time += Step;
            }
        }
        var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points.ToArray();
        arrays[(int)Mesh.ArrayType.Normal] = normals.ToArray();
        arrays[(int)Mesh.ArrayType.TexUV] = places.ToArray();
        arrays[(int)Mesh.ArrayType.TexUV2] = kinds.ToArray();
        arrays[(int)Mesh.ArrayType.Color] = tones.ToArray();
        arrays[(int)Mesh.ArrayType.Index] = corners.ToArray();
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        Mesh = mesh;
        MaterialOverride = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/rim_falls.gdshader"), RenderPriority = 2 };
        CastShadow = ShadowCastingSetting.Off;
    }

    // The rock as it is drawn, with its steps, and the water on it.
    private static float Bed(Vector3 at) => (float)Groundwork.Surface(at.X, at.Z) + .1f;

    // Over the last metres of rock, then free through the air or down the steepest way of the wall, whichever
    // is farther out, and a little way over the floor.
    private static List<(Vector3 At, bool Free)> Course(in Rim rim)
    {
        var course = new List<(Vector3, bool)>();
        var way = new Vector3(rim.Out.X, 0, rim.Out.Y);
        Vector3 at = rim.Lip - way * 2.5f, v = way * 1.6f;
        for (int landed = 0, k = 0; landed < 30 && k < 400; k++)
        {
            float bed = Bed(at);
            bool free = at.Y > bed && k > 0;
            if (!free)
            {
                at.Y = bed;
                // Along the rock, as fast as its friction lets it.
                const float reach = .7f;
                var steepest = new Vector3(Bed(at - Vector3.Right * reach) - Bed(at + Vector3.Right * reach), 0, Bed(at - Vector3.Back * reach) - Bed(at + Vector3.Back * reach)) / (2 * reach);
                if (rim.Lip.Y - at.Y > 2) way = (way + .35f * steepest).Normalized();
                float slope = (bed - Bed(at + .5f * way)) / .5f;
                float fast = Mathf.Clamp(Mathf.Sqrt(Mathf.Max(0, 9 * slope)), 1.4f, 7) / Mathf.Sqrt(1 + slope * slope);
                v = new(way.X * fast, -slope * fast, way.Z * fast);
                if (rim.Lip.Y - at.Y > 5 && slope < .3f) landed++;
            }
            else v.Y -= Gravity * Step;
            course.Add((at, free));
            at += v * Step;
        }
        return course;
    }
}
