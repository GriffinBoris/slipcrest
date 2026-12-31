using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Rendering.Terrain;

/// <summary>The lips of the curling waves. Pieces of one strip lie along every
/// coast that is steep enough under water. breaker.gdshaderinc finds the next few
/// crests for each and folds the strip over them.</summary>
internal static class Breakers
{
    // Segments along a piece, points across a crest, and the most crests between the
    // beach and the outermost bar. Far away every second point along a piece and two
    // fifths of the spray will do.
    private const int Long = 32, Across = 31, Waves = 5, Wide = 1024, Thrown = 640, Spare = 256;
    private const float Seen = 330, Close = 10, Skew = 1.5f;

    internal static void Stand(Node3D parent, ShaderMaterial water, ShaderMaterial spray)
    {
        var data = Godot.FileAccess.GetFileAsBytes("res://assets/island/fronts.bin");
        int lines = BitConverter.ToInt32(data), at = 4 + 4 * lines;
        var posts = new List<float>();
        var meshes = new (Mesh Mesh, ShaderMaterial Material, float From, float To)[Waves + 1][];
        for (int line = 0; line < lines; line++)
        {
            int count = BitConverter.ToInt32(data, 4 + 4 * line);
            var points = System.Runtime.InteropServices.MemoryMarshal.Cast<byte, float>(data.AsSpan(at, 24 * count));
            at += 24 * count;
            for (int from = 0; from < count - 1; from += Long)
            {
                int first = posts.Count / 4;
                float near = 999, far = 0;
                for (int i = 0; i <= Long; i++)
                {
                    var post = points.Slice(6 * Math.Min(from + i, count - 1), 6);
                    posts.AddRange(post[..4]);
                    (near, far) = (Math.Min(near, post[4]), Math.Max(far, post[5]));
                }
                if (far <= 0) continue;
                // From the trough before the innermost crest to the back of the outermost.
                var box = new Aabb(new(posts[4 * first], 0, posts[4 * first + 1]), Vector3.Zero);
                for (int i = first; i < posts.Count / 4; i++)
                    foreach (float run in stackalloc[] { near - 85, far - 40 })
                    {
                        var p = new Vector3(posts[4 * i] + run * posts[4 * i + 2], -4, posts[4 * i + 1] + run * posts[4 * i + 3]);
                        box = box.Expand(p).Expand(p + Vector3.Up * 14);
                    }
                // Crests lie one turn of their phase apart, and it is not the same all along the piece.
                int waves = Math.Min(Waves, 1 + (int)((1.9 * (Math.Sqrt(far + 40) - Math.Sqrt(near + 40)) + 2 * Skew) / Math.Tau));
                meshes[waves] ??= [(Strip(waves, 2), water, 0, Close), (Strip(waves, 1), water, Close, Seen),
                    (Puffs(waves, 0, Spare), spray, 0, Seen), (Puffs(waves, Spare, Thrown), spray, 0, Close)];
                float reach = box.Size.Length() / 2;
                foreach (var part in meshes[waves])
                {
                    var piece = new MeshInstance3D
                    {
                        Mesh = part.Mesh, MaterialOverride = part.Material, CustomAabb = box, CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
                        VisibilityRangeBegin = part.From > 0 ? part.From + reach : 0, VisibilityRangeEnd = part.To + reach
                    };
                    parent.AddChild(piece);
                    piece.SetInstanceShaderParameter("piece", new Vector3(first, near, far));
                }
            }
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
    private static ArrayMesh Strip(int waves, int finer)
    {
        var points = new List<Vector3>();
        var order = new List<int>();
        for (int wave = waves - 1; wave >= 0; wave--)
        {
            int start = points.Count;
            for (int j = Across - 1; j >= 0; j--)
                for (int i = 0; i <= Long * finer; i++) points.Add(new((float)i / finer, j, wave));
            for (int j = 0; j < Across - 1; j++)
                for (int i = 0; i < Long * finer; i++)
                {
                    int a = start + j * (Long * finer + 1) + i, b = a + 1, c = a + Long * finer + 1, d = c + 1;
                    order.AddRange([a, c, b, b, c, d]);
                }
        }
        return Build(points, order);
    }

    // X is the post, Y a number of its own for each puff and Z the crest.
    private static ArrayMesh Puffs(int waves, int from, int to)
    {
        var points = new List<Vector3>();
        var corners = new List<Vector2>();
        var order = new List<int>();
        for (int wave = waves - 1; wave >= 0; wave--)
            for (int n = from; n < to; n++)
            {
                int at = points.Count;
                for (int corner = 0; corner < 4; corner++)
                {
                    points.Add(new((n - from + .5f) * Long / (to - from), n, wave));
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
