using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Rendering.Terrain;

/// <summary>The lips of the curling waves. Pieces of one strip lie along every
/// coast that is steep enough under water. breaker.gdshaderinc finds the next few
/// crests for each and folds the strip over them.</summary>
internal static class Breakers
{
    // Segments along a piece, points across a crest, and crests between the beach
    // and the outermost bar.
    private const int Long = 32, Across = 31, Waves = 4, Wide = 1024, Finer = 2, Thrown = 640;
    private const float Seen = 330;

    internal static void Stand(Node3D parent, ShaderMaterial water, ShaderMaterial spray)
    {
        var data = Godot.FileAccess.GetFileAsBytes("res://assets/island/fronts.bin");
        int lines = BitConverter.ToInt32(data), at = 4 + 4 * lines;
        var posts = new List<float>();
        Mesh strip = Strip(), puffs = Puffs();
        for (int line = 0; line < lines; line++)
        {
            int count = BitConverter.ToInt32(data, 4 + 4 * line);
            for (int from = 0; from < count - 1; from += Long)
            {
                int first = posts.Count / 4;
                var box = new Aabb();
                for (int i = 0; i <= Long; i++)
                {
                    var post = System.Runtime.InteropServices.MemoryMarshal.Cast<byte, float>(data.AsSpan(at + 16 * Math.Min(from + i, count - 1), 16));
                    posts.AddRange(post);
                    foreach (float run in stackalloc[] { -90f, 280f })
                    {
                        var p = new Vector3(post[0] + run * post[2], -4, post[1] + run * post[3]);
                        box = i == 0 && run < 0 ? new(p, Vector3.Zero) : box.Expand(p).Expand(p + Vector3.Up * 14);
                    }
                }
                foreach (var (mesh, material) in new[] { (strip, water), (puffs, spray) })
                {
                    var piece = new MeshInstance3D
                    {
                        Mesh = mesh, MaterialOverride = material, CustomAabb = box, CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
                        VisibilityRangeEnd = Seen + box.Size.Length() / 2
                    };
                    parent.AddChild(piece);
                    piece.SetInstanceShaderParameter("first", (float)first);
                }
            }
            at += 16 * count;
        }
        int rows = (posts.Count / 4 + Wide - 1) / Wide;
        while (posts.Count < rows * Wide * 4) posts.Add(0);
        var raw = System.Runtime.InteropServices.MemoryMarshal.AsBytes(System.Runtime.InteropServices.CollectionsMarshal.AsSpan(posts)).ToArray();
        using var image = Image.CreateFromData(Wide, rows, false, Image.Format.Rgbaf, raw);
        var stations = ImageTexture.CreateFromImage(image);
        water.SetShaderParameter("stations", stations);
        spray.SetShaderParameter("stations", stations);
    }

    // X is the post, Y the point of the outline and Z the crest. The far crest is
    // drawn first, and in each the trough before the wall before the lip.
    private static ArrayMesh Strip()
    {
        var points = new List<Vector3>();
        var order = new List<int>();
        for (int wave = Waves - 1; wave >= 0; wave--)
        {
            int start = points.Count;
            for (int j = Across - 1; j >= 0; j--)
                for (int i = 0; i <= Long * Finer; i++) points.Add(new((float)i / Finer, j, wave));
            for (int j = 0; j < Across - 1; j++)
                for (int i = 0; i < Long * Finer; i++)
                {
                    int a = start + j * (Long * Finer + 1) + i, b = a + 1, c = a + Long * Finer + 1, d = c + 1;
                    order.AddRange([a, c, b, b, c, d]);
                }
        }
        return Build(points, order);
    }

    // X is the post, Y a number of its own for each puff and Z the crest.
    private static ArrayMesh Puffs()
    {
        var points = new List<Vector3>();
        var corners = new List<Vector2>();
        var order = new List<int>();
        for (int wave = Waves - 1; wave >= 0; wave--)
            for (int n = 0; n < Thrown; n++)
            {
                int at = points.Count;
                for (int corner = 0; corner < 4; corner++)
                {
                    points.Add(new((n + .5f) * Long / Thrown, n, wave));
                    corners.Add(new(corner & 1, corner >> 1));
                }
                order.AddRange([at, at + 1, at + 2, at + 1, at + 3, at + 2]);
            }
        return Build(points, order, corners);
    }

    private static ArrayMesh Build(List<Vector3> points, List<int> order, List<Vector2>? corners = null)
    {
        var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points.ToArray();
        if (corners != null) arrays[(int)Mesh.ArrayType.TexUV] = corners.ToArray();
        arrays[(int)Mesh.ArrayType.Index] = order.ToArray();
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return mesh;
    }
}
