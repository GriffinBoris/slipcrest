using Godot;

namespace Slipcrest.Rendering.Effects;

public partial class WheelSpray
{
    private static ArrayMesh? _pieces, _fewPieces;

    // The solid pieces of one strip: a few lumps, many crumbs and twice as many chips, which
    // are four corners each and only drawn close by. All are balls here. lump.gdshader gives
    // each its shape and place. They cast no shade of their own: the sheet that they fly in does.
    private static ArrayMesh PieceMesh(bool lean)
    {
        ref var mesh = ref lean ? ref _fewPieces : ref _pieces;
        if (mesh != null) return mesh;
        mesh = new ArrayMesh();
        var points = new List<Vector3>();
        var turns = new List<Vector2>();
        var kinds = new List<Vector2>();
        var indices = new List<int>();
        int large = lean ? 3 : 8, small = lean ? 20 : 84, chips = lean ? 24 : 168, all = large + small + chips;
        for (int i = 0; i < all; i++)
        {
            bool big = i < large, chip = i >= large + small;
            if (chip)
            {
                int corner = points.Count;
                points.AddRange([new(.58f, .58f, .58f), new(-.58f, -.58f, .58f), new(-.58f, .58f, -.58f), new(.58f, -.58f, -.58f)]);
                indices.AddRange([corner, corner + 1, corner + 2, corner, corner + 3, corner + 1, corner, corner + 2, corner + 3, corner + 1, corner + 3, corner + 2]);
                float turn = (i - large - small + .5f) / chips;
                for (int k = 0; k < 4; k++)
                {
                    turns.Add(new(turn, 1));
                    kinds.Add(new((i + .5f) / all, 0));
                }
                continue;
            }
            int rings = big ? 7 : 2, sides = big ? 4 : 3, first = points.Count, last = first + 1 + rings * sides;
            points.Add(Vector3.Back);
            for (int j = 1; j <= rings; j++)
                for (int k = 0; k < sides; k++)
                {
                    float up = Mathf.Pi * j / (rings + 1), round = Mathf.Tau * (k + .5f * (j & 1)) / sides;
                    points.Add(new(Mathf.Sin(up) * Mathf.Cos(round), Mathf.Sin(up) * Mathf.Sin(round), Mathf.Cos(up)));
                }
            points.Add(Vector3.Forward);
            for (int k = 0; k < sides; k++)
            {
                int next = (k + 1) % sides;
                indices.AddRange([first, first + 1 + next, first + 1 + k, last, last - sides + k, last - sides + next]);
                for (int j = 0; j < rings - 1; j++)
                {
                    int a = first + 1 + j * sides, b = a + sides;
                    // Every other ring is turned by half a side.
                    indices.AddRange((j & 1) == 0 ? [a + k, a + next, b + k, a + next, b + next, b + k] : [a + k, b + next, b + k, a + k, a + next, b + next]);
                }
            }
            float rank = big ? (i + .5f) / large : (i - large + .5f) / small;
            while (turns.Count < points.Count)
            {
                turns.Add(new(rank, 0));
                kinds.Add(new((i + .5f) / all, big ? 1 : 0));
            }
        }
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points.ToArray();
        arrays[(int)Mesh.ArrayType.Normal] = points.ToArray();
        arrays[(int)Mesh.ArrayType.TexUV] = turns.ToArray();
        arrays[(int)Mesh.ArrayType.TexUV2] = kinds.ToArray();
        arrays[(int)Mesh.ArrayType.Index] = indices.ToArray();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return mesh;
    }
}
