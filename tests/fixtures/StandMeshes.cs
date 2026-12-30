using Godot;
using static System.MathF;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Rendering.Terrain;

/// <summary>Six reusable, metre-scale coastal tree forms. Every level
/// of detail grows the same skeleton and consumes the same random stream.</summary>
internal sealed class StandMeshes
{
    private readonly List<Vector3> _points = new(5200);
    private readonly List<Vector3> _normals = new(5200);
    private readonly List<Vector2> _uv = new(5200), _leaf = new(5200);
    private readonly List<Color> _tint = new(5200);
    private readonly List<int> _faces = new(9300);
    private readonly Random _rng;
    private readonly int _variant, _lod;
    private readonly bool _pine;

    private StandMeshes(int variant, int lod)
    {
        _variant = variant;
        _pine = variant < 3;
        _lod = lod;
        _rng = new Random(60154 + 374 * variant);
    }

    private float Range(float start, float end) => start + (end - start) * _rng.NextSingle();
    private static Vector3 Direction(float a) => new(Cos(a), 0, Sin(a));

    private void Point(Vector3 v, Vector3 n, Vector2 uv, float layer, float life, Color tint)
    {
        _points.Add(v);
        _normals.Add(n);
        _uv.Add(uv);
        _leaf.Add(new(layer, life));
        _tint.Add(tint);
    }

    private void Quad(int p, int q, int r, int s)
    {
        _faces.Add(p); _faces.Add(r); _faces.Add(q);
        _faces.Add(q); _faces.Add(r); _faces.Add(s);
    }

    private ArrayMesh Build()
    {
        using var streams = new GArray();
        streams.Resize((int)Mesh.ArrayType.Max);
        streams[(int)Mesh.ArrayType.Vertex] = _points.ToArray();
        streams[(int)Mesh.ArrayType.Normal] = _normals.ToArray();
        streams[(int)Mesh.ArrayType.TexUV] = _uv.ToArray();
        streams[(int)Mesh.ArrayType.TexUV2] = _leaf.ToArray();
        streams[(int)Mesh.ArrayType.Color] = _tint.ToArray();
        streams[(int)Mesh.ArrayType.Index] = _faces.ToArray();
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, streams);
        return mesh;
    }

    // Follow the local frame to keep bark running around a bent stem.
    // The ridges continue below ground to form a flared root collar.
    private void Stem(ReadOnlySpan<Vector3> path, float radius, float tip, int sides, bool trunk = false)
    {
        if (sides < 3) return;
        Vector3 radial = new(1, 0, 0);
        float travel = 0;
        int step = sides + 1;
        float repeat = _pine ? 2 : 1;
        float circumference = Max(.15f, Tau * radius / repeat);
        if (trunk) circumference = Round(circumference);
        for (int j = 0; j < path.Length; j++)
        {
            var p = path[j];
            float t = (float)j / (path.Length - 1);
            var axis = (path[System.Math.Min(path.Length - 1, j + 1)] - path[System.Math.Max(0, j - 1)]).Normalized();
            radial = radial.Slide(axis);
            if (radial.LengthSquared() < .002f) radial = Vector3.Up.Slide(axis);
            radial = radial.Normalized();
            var tangent = axis.Cross(radial);
            if (j > 0) travel += p.DistanceTo(path[j - 1]);
            float r = Mathf.Lerp(radius, tip, t);
            if (trunk)
            {
                float height = p.Y / (_pine ? 16.4f : 10.8f);
                r = Mathf.Lerp(radius, tip, Max(0, height));
                r *= 1 + .91f * Exp(-2.46f * Max(0, p.Y));
                // Close the bole inside the limbs that grow from it.
                if (!_pine && j == path.Length - 1) r *= .30f;
            }
            float shade = (.64f + .32f * Mathf.SmoothStep(-.13f, 1.75f, p.Y)) * (1 - .22f * t);
            var bark = (_pine ? new Color(.126f, .066f, .037f) : new Color(.183f, .156f, .116f)) * shade;
            for (int k = 0; k <= sides; k++)
            {
                float u = (float)k / sides, a = u * Tau;
                var n = radial * Cos(a) + tangent * Sin(a);
                float rib = trunk ? 1 + (.046f + .16f * Exp(-p.Y * 1.47f)) * Sin(a * 5 + p.Y * .44f) : 1;
                int id = _points.Count;
                Point(p + n * (r * rib), n, new(u * circumference, -travel / repeat),
                    _pine ? -2 : -1, 0, bark);
                if (j > 0 && k > 0) Quad(id - step - 1, id - step, id - 1, id);
            }
        }
    }

    // A curved spray carries hundreds of needles or a pair of branching
    // leaflets. Bend the silhouette and light each spray as part of a crown.
    private void Spray(Vector3 root, Vector3 v, Vector3 span, Vector3 normal,
        int tile, Color tint, float length, bool bend)
    {
        var arc = Vector3.Up * length;
        int first = _points.Count;
        for (int j = 0; j <= (bend ? 2 : 1); j++)
        {
            float t = bend ? j * .5f : j;
            var p = root + v * t + arc * (4 * t * (1 - t));
            float tinting = .72f + .28f * t;
            for (int i = 0; i < 2; i++)
            {
                var side = span * (i - .5f);
                var n = (normal + side * .47f + v * (.22f * t)).Normalized();
                Point(p + side, n, new(i, 1 - t), tile, t, tint * tinting);
            }
            if (j > 0)
            {
                int q = first + j * 2;
                Quad(q - 2, q - 1, q, q + 1);
            }
        }
    }

    private void Roots(float radius)
    {
        for (int j = 0; j < 8; j++)
        {
            var side = Direction(j * (Tau / 8) + Range(-.14f, .14f));
            float len = Range(.63f, 1.56f);
            var m = side * .41f + Vector3.Up * Range(.09f, .22f);
            var toe = side * len - Vector3.Up * Range(.12f, .32f);
            if (_lod == 0) Stem([side * .09f + Vector3.Up * .55f, m, toe],
                radius * (.74f + .14f * (j % 3)), .022f, 6);
        }
    }

    private void Pine()
    {
        var lean = Direction(.89f * _variant) * Range(.46f, 1.38f);
        Vector3 Center(float h)
        {
            var t = h / 16.4f;
            var shift = new Vector3(.29f * Sin(7 * t), 0, .29f * Sin(5 * t));
            return Vector3.Up * h + lean * (t * t) + shift * t;
        }
        Span<Vector3> trunk = stackalloc Vector3[19];
        trunk[0] = Center(-.48f);
        trunk[1] = Center(.053f);
        trunk[2] = Center(.48f);
        for (int i = 3; i < trunk.Length; i++) trunk[i] = Center(1 + (i - 3) * 1.026f);
        Stem(trunk, .228f, .027f, _lod == 0 ? 12 : 5, true);
        Roots(.23f);
        float phase = Range(0, Tau);
        float skirt = 2.5f + _variant * 1.39f;
        for (int j = 0; j < 18; j++)
        {
            float height = 1.81f + .821f * j;
            float whorl = Range(.78f, 1.13f);
            phase += Range(1.84f, 2.58f);
            int count = _rng.Next(4, 8);
            for (int k = 0; k < count; k++)
            {
                float a = phase + (k + Range(-.28f, .28f)) * Tau / count;
                float y = height + Range(-.31f, .31f);
                float t = Mathf.Clamp((y - skirt) / (16.7f - skirt), 0, 1);
                // Snow load and age draw the lower limbs down. The crown tapers
                // to one leader instead of ending in a tuft.
                float reach = (.13f + 3.32f * Pow(1 - t, .82f)) * Range(.74f, 1.19f) * whorl;
                var root = Center(y);
                var dir = Direction(a);
                var side = Vector3.Up.Cross(dir);
                float rise = Range(-.20f, .13f) - .13f * (1 - t) + .66f * t * t;
                bool dead = y < skirt + Range(-.92f, 1.3f) || (_rng.NextSingle() < .045f && j < 14);
                var outer = (dir + Vector3.Up * rise) * reach;
                float bend = Range(-.32f, .03f);
                var elbow = root + outer * .48f + Vector3.Up * bend * reach;
                var end = root + outer;
                if (dead)
                {
                    if (_lod == 0) Stem([root, root.Lerp(elbow, .78f)], .048f, .016f, 4);
                    continue;
                }
                if (_lod == 0) Stem([root, elbow, end], .046f * whorl, .008f, 4);
                float lit = Range(.78f, 1.26f) * (.66f + .52f * t);
                float warm = Range(.78f, 1.27f);
                var green = new Color(.056f * warm, .116f, .039f) * lit;
                float size = Min(1.53f, .60f * reach + .25f);
                for (int l = 0; l < 7; l++)
                {
                    int sign = l % 2 == 0 ? 1 : -1;
                    float progress = .17f + .114f * l;
                    var at = progress < .48f ? root.Lerp(elbow, progress / .48f) : elbow.Lerp(end, (progress - .48f) / .52f);
                    var spread = dir * Range(.44f, .87f) + side * (sign * Range(.45f, .96f));
                    if (l == 6) spread = dir;
                    float sweep = Range(-.36f, .33f) + t * .27f;
                    var axis = spread + Vector3.Up * sweep;
                    var across = Vector3.Up.Cross(spread).Normalized();
                    var span = across.Rotated(axis.Normalized(), Range(-.9f, .9f));
                    var normal = (Vector3.Up + .47f * spread).Normalized();
                    float s = size * Range(.71f, 1.18f);
                    if (_lod != 0 && l is not (2 or 5 or 6)) continue;
                    float width = s * (_lod == 0 ? 1.17f : 1.86f);
                    if (_lod != 0) { s *= 1.34f; at -= dir * .26f; }
                    Spray(at, axis * s, span * width, normal, l % 2, green * Sky(progress), -.125f * s, _lod == 0 && l % 2 == 0);
                }
            }
        }
        var tip = Center(15.3f);
        var fresh = new Color(.066f, .131f, .044f);
        for (int j = 0; j < 4; j++)
        {
            var side = Direction(phase + j * PI / 4);
            Spray(tip, Vector3.Up * (1.52f - .09f * j), side * .74f, (Vector3.Up + side.Cross(Vector3.Up)).Normalized(), j % 2, fresh, 0, false);
        }
    }

    // Light reaching a spray through the foliage outside it. The impostors
    // project these colours, so the crown keeps its depth at any distance.
    private static float Sky(float outward) => .42f + .74f * Mathf.SmoothStep(.12f, .92f, outward);

    private void Alder()
    {
        float bias = .57f * _variant;
        var lean = Direction(bias);
        float split = 1.48f + (_variant - 3) * .77f;
        var fork = Vector3.Up * split + lean * .176f;
        Stem([new(0, -.47f, 0), new(0, .07f, 0), lean * .065f + Vector3.Up * .68f, fork, fork + (Vector3.Up + lean * .3f) * .24f], .181f, .118f, _lod == 0 ? 12 : 7, true);
        Roots(.197f);
        // Each fork reaches for a different opening in the canopy.
        int count = _variant == 4 ? 4 : 5;
        for (int j = 0; j < count; j++)
        {
            float angle = bias + (Tau * j / (count - 1)) + Range(-.43f, .43f);
            var dir = Direction(angle);
            float top = j == 0 ? 10.8f : Range(6.7f, 10.14f);
            float spread = j == 0 ? .53f : Range(1.89f, 3.08f);
            var axis = dir * spread + Vector3.Up * (top - split);
            var elbow = Direction(angle + .67f) * Range(.04f, .91f);
            Vector3 Leader(float t) => fork + axis * t + elbow * Sin(PI * t) + lean * .33f * t;
            // Start inside the bole, so the bark closes over the fork.
            Stem([fork - Vector3.Up * .34f - lean * .02f, fork + axis * .03f, Leader(.21f), Leader(.49f), Leader(.74f), Leader(1)], j == 0 ? .150f : .118f, .018f, _lod == 0 ? 7 : 4);
            for (int i = 0; i < 10; i++)
            {
                float t = .19f + i * .084f + Range(-.036f, .036f);
                var root = Leader(t);
                float azimuth = j == 0 ? angle + i * 2.44f : angle + (i % 2 == 0 ? 1 : -1) * Range(.13f, 2.21f);
                var ray = Direction(azimuth);
                float size = Range(.69f, 1.14f) * (1.12f - .22f * t);
                var limb = ray * ((1.68f - .93f * t) * size) + Vector3.Up * Range(.57f, 1.52f);
                var middle = root + limb * .52f + Vector3.Down * Range(.12f, .43f);
                var end = root + limb;
                float warmth = Range(.79f, 1.23f);
                var leaf = new Color(.086f * warmth, .142f, .036f) * Range(.70f, 1.20f) * (.62f + .47f * t);
                if (_lod == 0) Stem([root, middle, end], .043f, .006f, 4);
                for (int b = 0; b < 8; b++)
                {
                    float branch = b * 2.36f;
                    var r = Direction(azimuth + branch);
                    var at = middle.Lerp(end, b * .18f - .34f);
                    var n = (r * .84f + .4f * ray + Vector3.Up * Range(.42f, 1.04f)).Normalized();
                    var a = (r * Range(.48f, 1.22f) + ray * Range(.29f, .88f) + Vector3.Up * Range(-.55f, .93f)).Normalized();
                    var across = a.Cross(Vector3.Up).Normalized().Rotated(a, Range(-1.42f, 1.42f));
                    float radius = Range(1.21f, 1.91f) * size;
                    if (_lod != 0 && b % 2 == 1 && b != 7) continue;
                    if (_lod != 0) radius *= 1.17f;
                    Spray(at, a * radius, across * (radius * 1.26f), n, 2 + b % 2, leaf * Sky(.31f + .62f * new Vector2(at.X, at.Z).Length() / 3.3f + .25f * t), .123f * radius, _lod == 0 && b % 2 == 0);
                }
            }
        }
    }

    private void Tuft(int kind)
    {
        int leaves = kind == 7 ? 7 : kind == 4 ? 5 : 4;
        var color = kind switch
        {
            4 => new Color(.205f, .184f, .088f),
            5 => new Color(.120f, .155f, .050f),
            6 => new Color(.111f, .163f, .032f),
            _ => new Color(.073f, .159f, .029f)
        };
        for (int i = 0; i < leaves; i++)
        {
            var dir = Direction(2.4f * i);
            var side = Vector3.Up.Cross(dir);
            float rise = Range(.75f, 1.21f);
            float spread = kind == 7 ? Range(.27f, .87f) : Range(.1f, .29f);
            var tip = dir * spread + Vector3.Up * (rise * (kind == 7 ? .41f : 1));
            var at = dir * Range(.014f, .13f) - Vector3.Up * .064f;
            float width = kind == 7 ? .545f : kind == 6 ? .65f : 1.13f;
            Spray(at, tip, side * width, (Vector3.Up + dir * .74f).Normalized(), kind, color * Range(.81f, 1.23f),
                kind == 7 ? .145f : .027f, true);
        }
    }

    // Head-high brush for the edge of a stand. Salal is a low dome of dark
    // leaves, and alder shoots stand up through it on thin stems.
    private void Thicket(bool alder)
    {
        int count = alder ? 17 : 15;
        var color = alder ? new Color(.088f, .140f, .038f) : new Color(.050f, .098f, .032f);
        for (int i = 0; i < count; i++)
        {
            float t = (i + .5f) / count;
            var dir = Direction(2.39996f * i + Range(-.3f, .3f));
            Vector3 root, axis;
            float size;
            if (alder)
            {
                float height = .25f + 1.35f * t;
                var foot = Direction(2.1f * (i % 3)) * .12f;
                root = foot + (Direction(2.1f * (i % 3)) * .30f + Vector3.Up) * height;
                if (i < 3) Stem([foot - Vector3.Up * .1f, foot + (Direction(2.1f * i) * .30f + Vector3.Up) * 1.65f], .021f, .005f, 4);
                axis = (dir * Range(.7f, 1.1f) + Vector3.Up * (.25f + .9f * t)).Normalized();
                size = Range(.62f, .92f) * (1.15f - .35f * t);
            }
            else
            {
                root = dir * (.30f * Sqrt(t)) - Vector3.Up * .06f;
                axis = (dir * (.25f + 1.1f * t) + Vector3.Up * Range(.62f, .95f)).Normalized();
                size = Range(.68f, 1.0f) * (1.12f - .30f * t);
            }
            var across = axis.Cross(Vector3.Up).Normalized().Rotated(axis, Range(-.8f, .8f));
            var normal = (dir * .55f + Vector3.Up).Normalized();
            Spray(root, axis * size, across * (size * 1.15f), normal, 2 + i % 2,
                color * Range(.72f, 1.28f) * (.74f + .4f * t), -.05f * size, true);
        }
    }

    internal static ArrayMesh Brush(bool alder)
    {
        var bush = new StandMeshes(alder ? 9 : 8, 0);
        bush.Thicket(alder);
        return bush.Build();
    }

    internal static ArrayMesh Tree(int variant, int lod)
    {
        var stand = new StandMeshes(variant, lod);
        if (stand._pine) stand.Pine();
        else stand.Alder();
        return stand.Build();
    }

    internal static ArrayMesh Cover(int tile)
    {
        var grass = new StandMeshes(tile, 0);
        grass.Tuft(tile);
        return grass.Build();
    }
}
