using Godot;
using static System.MathF;
using GArray = Godot.Collections.Array;

namespace Slipcrest.World;

/// <summary>The surface of one plant while it grows: folded sprays of leaves,
/// limbs, and a bole whose roots spread into the ground. UV2 names the layer of
/// the artwork and how far a point sways.</summary>
internal sealed class PlantSkin(int seed)
{
    // The leaf area of a spray as a part of its square.
    private const float Density = .24f;
    private readonly List<Vector3> _points = [], _normals = [];
    private readonly List<Vector2> _uv = [], _leaf = [];
    private readonly List<Color> _tint = [];
    private readonly List<int> _faces = [];
    private readonly List<(Vector3 At, float Area)> _cover = [];
    private readonly Random _rng = new(seed);

    internal int Count => _points.Count;
    internal float Range(float start, float end) => start + (end - start) * _rng.NextSingle();
    internal int Pick(int start, int end) => _rng.Next(start, end);
    internal static Vector3 Direction(float a) => new(Cos(a), 0, Sin(a));

    internal int Point(Vector3 v, Vector3 n, Vector2 uv, float layer, float life, Color tint)
    {
        _points.Add(v);
        _normals.Add(n);
        _uv.Add(uv);
        _leaf.Add(new(layer, life));
        _tint.Add(tint);
        return _points.Count - 1;
    }

    internal void Move(int id, Vector3 to) => _points[id] = to;
    internal Vector3 At(int id) => _points[id];
    internal void Triangle(int p, int q, int r)
    {
        _faces.Add(p); _faces.Add(q); _faces.Add(r);
    }

    /// <summary>Two rows of two corners.</summary>
    internal void Quad(int p, int q, int r, int s)
    {
        Triangle(p, r, q);
        Triangle(q, r, s);
    }

    /// <summary>The skylight inside the leaves that this skin has gathered.</summary>
    internal CrownShade Shade()
    {
        var low = Vector3.Inf;
        var high = -Vector3.Inf;
        foreach (var (at, _) in _cover) (low, high) = (low.Min(at), high.Max(at));
        var shade = new CrownShade(low, high);
        // A spray is about as large as a few cells, so spread its area.
        foreach (var (at, area) in _cover)
            for (int i = 0; i < 6; i++) shade.Add(at + new Vector3(Range(-1, 1), Range(-.6f, .6f), Range(-1, 1)) * Sqrt(area), area / 6);
        return shade;
    }

    /// <summary>Points under a closed crown keep the share `dark` of their colour.</summary>
    internal void Tint(CrownShade shade, float dark)
    {
        for (int i = 0; i < _points.Count; i++)
            _tint[i] = new Color(_tint[i] * Mathf.Lerp(dark, 1.10f, Pow(shade.At(_points[i]), .75f)), _tint[i].A);
    }

    /// <summary>Add this skin to a mesh.</summary>
    internal ArrayMesh Commit(ArrayMesh mesh, Material? material = null)
    {
        using var streams = new GArray();
        streams.Resize((int)Mesh.ArrayType.Max);
        streams[(int)Mesh.ArrayType.Vertex] = _points.ToArray();
        streams[(int)Mesh.ArrayType.Normal] = _normals.ToArray();
        streams[(int)Mesh.ArrayType.TexUV] = _uv.ToArray();
        streams[(int)Mesh.ArrayType.TexUV2] = _leaf.ToArray();
        streams[(int)Mesh.ArrayType.Color] = _tint.ToArray();
        streams[(int)Mesh.ArrayType.Index] = _faces.ToArray();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, streams);
        if (material != null) mesh.SurfaceSetMaterial(mesh.GetSurfaceCount() - 1, material);
        return mesh;
    }

    /// <summary>A limb. The frame follows the path, so bark runs around a bend.
    /// `repeat` is the width of the bark scan in metres.</summary>
    internal void Stem(ReadOnlySpan<Vector3> path, float radius, float tip, int sides, Color bark, float layer, float repeat)
    {
        Vector3 radial = new(1, 0, 0);
        float travel = 0, wrap = MathF.Max(.12f, Tau * radius / repeat);
        int step = sides + 1;
        for (int j = 0; j < path.Length; j++)
        {
            var axis = (path[System.Math.Min(path.Length - 1, j + 1)] - path[System.Math.Max(0, j - 1)]).Normalized();
            radial = radial.Slide(axis);
            if (radial.LengthSquared() < .002f) radial = Vector3.Up.Slide(axis);
            radial = radial.Normalized();
            var tangent = axis.Cross(radial);
            if (j > 0) travel += path[j].DistanceTo(path[j - 1]);
            float r = Mathf.Lerp(radius, tip, Pow((float)j / (path.Length - 1), .8f));
            for (int k = 0; k <= sides; k++)
            {
                float u = (float)k / sides;
                var n = radial * Cos(u * Tau) + tangent * Sin(u * Tau);
                int id = Point(path[j] + n * r, n, new(u * wrap, -travel / repeat), layer, 0, bark);
                if (j > 0 && k > 0) Quad(id - step - 1, id - step, id - 1, id);
            }
        }
    }

    /// <summary>The bole and its roots as one skin. Each root is a ridge that
    /// rises out of the ground, climbs the trunk and fades into it. `soil` is
    /// the colour that creeps up from the ground.</summary>
    internal void Bole(Func<float, Vector3> center, Func<float, float> girth, ReadOnlySpan<float> heights, int roots, float reach,
        Color bark, float layer, float repeat, Color moss, Color soil)
    {
        const int sides = 44;
        float radius = girth(.5f), turn = Range(0, Tau), wrap = MathF.Max(1, Round(Tau * radius / repeat));
        Span<Vector3> root = stackalloc Vector3[roots]; // angle, reach, width
        for (int i = 0; i < roots; i++) root[i] = new(turn + (i + Range(-.27f, .27f)) * Tau / roots, reach * Range(.36f, 1), Range(.17f, .27f));
        var skin = new Vector3[heights.Length, sides + 1];
        for (int j = 0; j < heights.Length; j++)
            for (int k = 0; k <= sides; k++)
            {
                float a = (float)(k % sides) / sides * Tau, y = heights[j], rise = MathF.Max(0, y);
                // Old trees are never round. The lobes turn slowly on the way up.
                float r = girth(y) * (1 + .05f * Sin(3 * a + y * .5f + turn) + .035f * Sin(5 * a - y * .9f) + .022f * Sin(11 * a + 4 * Sin(y * 2.3f)) + .30f * Exp(-rise * 1.9f));
                foreach (var ridge in root)
                {
                    float away = Mathf.AngleDifference(a, ridge.X + .25f * Sin(6 * ridge.Y) * Exp(-rise * 3)) / ridge.Z;
                    r += radius * ridge.Y * (3.3f * Exp(-rise * 6.2f - away * away * (1 + rise)) + .30f * Exp(-rise * 1.5f - away * away * .4f));
                }
                skin[j, k] = center(y) + Direction(a) * r;
            }
        var travel = new float[sides + 1];
        for (int j = 0; j < heights.Length; j++)
            for (int k = 0; k <= sides; k++)
            {
                var p = skin[j, k];
                if (j > 0) travel[k] += p.DistanceTo(skin[j - 1, k]);
                var around = skin[j, k == sides ? 1 : k + 1] - skin[j, k == 0 ? sides - 1 : k - 1];
                var along = skin[System.Math.Min(heights.Length - 1, j + 1), k] - skin[System.Math.Max(0, j - 1), k];
                float a = (float)k / sides * Tau;
                float damp = 1 - Mathf.SmoothStep(0, .42f, p.Y - .10f - .16f * Sin(6 * a + turn) * Sin(2 * a));
                float green = (1 - Mathf.SmoothStep(.15f, 1.9f, p.Y)) * Mathf.SmoothStep(-.1f, .8f, Cos(a - 3.9f) + .35f * Sin(9 * a));
                var tint = (bark * (.80f + .20f * Mathf.SmoothStep(.2f, 2.4f, p.Y))).Lerp(moss, moss.A * green).Lerp(soil, soil.A * damp);
                int id = Point(p, along.Cross(around).Normalized(), new((float)k / sides * wrap, -travel[k] / repeat), layer, 0, new(tint, bark.A));
                if (j > 0 && k > 0) Quad(id - sides - 1, id - sides - 2, id, id - 1);
            }
    }

    /// <summary>A spray folded along its stem and drooping towards the tip. The
    /// normal is that of the crown, and the artwork adds the one of each leaf.</summary>
    internal void Spray(Vector3 root, Vector3 reach, float width, float roll, float fold, float droop, Vector3 normal, int layer, Color tint, int rows = 2)
    {
        var axis = reach.Normalized();
        var side = axis.Cross(MathF.Abs(axis.Y) > .96f ? Vector3.Right : Vector3.Up).Normalized().Rotated(axis, roll);
        var lift = side.Cross(axis);
        int columns = fold == 0 ? 1 : 2;
        for (int j = 0; j <= rows; j++)
        {
            float t = (float)j / rows;
            var stem = root + reach * t + Vector3.Down * (droop * reach.Length() * t * t);
            for (int i = 0; i <= columns; i++)
            {
                float u = (float)i / columns, out_ = u - .5f;
                int id = Point(stem + side * (out_ * width) - lift * (fold * MathF.Abs(out_) * width), (normal + side * (out_ * .5f)).Normalized(),
                    new(u, 1 - t), layer, t, tint);
                if (j > 0 && i > 0) Quad(id - columns - 2, id - columns - 1, id - 1, id);
            }
        }
        Shadow(root + reach * .5f, reach.Length() * width);
    }

    /// <summary>A square of foliage that hides the sky from the rest.</summary>
    internal void Shadow(Vector3 at, float square) => _cover.Add((at, square * Density));
}
