using Godot;
using static System.Math;
using GDict = Godot.Collections.Dictionary;

namespace Slipcrest.Runtime;

public partial class DesertPlants : RefCounted
{
    // Shared, seeded meshes. Bark and foliage batch independently, so only
    // the leaves need a two-sided alpha test in the shadow pass.
    public const double HEIGHT = 7.6;
    // The number of each far form in stand_forms.gdshaderinc.
    internal static int Form(string kind) => kind switch { "palm" => 6, "tree" => 7, "bush" => 10, "creosote" => 11, "snag" => 12, "tamarisk" => 19, _ => 0 };
    // Where the mesh of a landmark plant hands over to it, in metres.
    internal static float Near(string kind) => kind switch { "palm" or "tree" => 60, "bush" => 36, _ => 0 };
    private const int Acacia = 0, Saltbush = 2, Frond = 3;
    private const float Golden = 2.39996f;
    public static GDict meshes = new();
    private readonly RandomNumberGenerator _rng = new();
    private readonly SurfaceTool _wood = new(), _leaves = new();
    private Vector3 _heart, _girth;

    public static ArrayMesh plant(string kind)
    {
        if (!meshes.ContainsKey(kind)) meshes[kind] = new DesertPlants().build(kind);
        return meshes[kind].As<ArrayMesh>();
    }

    private ArrayMesh build(string kind)
    {
        _rng.Seed = kind == "tree" ? 87534u : 8103u;
        _wood.Begin(Mesh.PrimitiveType.Triangles);
        _leaves.Begin(Mesh.PrimitiveType.Triangles);
        if (kind == "tree") Tree();
        else if (kind == "bush") Shrub();
        else if (kind == "palm") Palm();
        else if (kind == "creosote") Creosote();
        else if (kind == "snag") Snag();
        else if (kind == "tamarisk") Tamarisk();
        var bark = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/bark.gdshader") };
        bark.SetShaderParameter("estuary_map", GroundMaterial.COAST);
        bark.SetShaderParameter("plant", Form(kind));
        _wood.SetMaterial(bark);
        _wood.Index();
        var mesh = _wood.Commit();
        if (kind == "snag") return mesh;
        var foliage = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/foliage.gdshader") };
        foliage.SetShaderParameter("sprays", GD.Load<Texture2D>("res://assets/ground/foliage.png"));
        foliage.SetShaderParameter("plant", Form(kind));
        _leaves.SetMaterial(foliage);
        _leaves.Index();
        return _leaves.Commit(mesh);
    }

    private float Span(double low, double high) => _rng.RandfRange((float)low, (float)high);
    private static Vector3 Around(float angle) => Vector3.Right.Rotated(Vector3.Up, angle);

    /// <summary>One continuous skin around a path. Lobes run along the wood, and
    /// a flare spreads the foot into buttressed roots.</summary>
    private void Tube(Vector3[] path, float[] radius, Color hue, int sides, float flare = 0)
    {
        var axis = path[0].DirectionTo(path[1]);
        var side = axis.Cross(Abs(axis.Z) < .9 ? Vector3.Back : Vector3.Right).Normalized();
        float turn = Span(0, Tau), run = 0;
        int wraps = Max(1, Mathf.RoundToInt(Tau * radius[0] / .62));
        float scale = wraps / (float)(Tau * radius[0]);
        var tint = hue.SrgbToLinear();
        var rings = new (Vector3 At, Vector3 Normal, Vector2 Uv)[path.Length, sides + 1];
        for (int i = 0; i < path.Length; i++)
        {
            int from = Max(0, i - 1), to = Min(path.Length - 1, i + 1);
            axis = path[from].DirectionTo(path[to]);
            side = side.Slide(axis).Normalized();
            if (i > 0) run += path[i].DistanceTo(path[i - 1]);
            float taper = (radius[from] - radius[to]) / Max(.001f, path[from].DistanceTo(path[to]));
            float foot = flare * MathF.Pow(Max(0, 1 - run / 1.05f), 2.6f);
            for (int j = 0; j <= sides; j++)
            {
                float angle = (float)Tau * j / sides, phase = angle + turn;
                float lobe = .075f * MathF.Sin(3 * phase + run * .8f) + .045f * MathF.Sin(5 * phase - run * 1.1f);
                float root = foot * (.32f + .68f * MathF.Pow(.5f + .5f * MathF.Sin(5 * phase), 2));
                var ray = side.Rotated(axis, angle);
                rings[i, j] = (path[i] + ray * (radius[i] * (1 + lobe + root)), (ray + axis * (taper + foot * .5f)).Normalized(),
                    new((float)wraps * j / sides, run * scale));
            }
        }
        for (int i = 0; i + 1 < path.Length; i++)
            for (int j = 0; j < sides; j++)
                foreach (var (di, dj) in new[] { (0, 0), (1, 0), (0, 1), (1, 0), (1, 1), (0, 1) })
                {
                    var (at, normal, uv) = rings[i + di, j + dj];
                    _wood.SetNormal(normal);
                    _wood.SetColor(new Color(tint, 0));
                    _wood.SetUV(uv);
                    _wood.AddVertex(at);
                }
    }

    /// <summary>A limb that sags or bows between its ends, rather than a straight rod.</summary>
    private Vector3[] Bough(Vector3 a, Vector3 b, float r0, float r1, Color hue, int rows, int sides, float bow = .13f)
    {
        var across = a.DirectionTo(b).Cross(Vector3.Up).Normalized();
        var bend = across.Rotated(a.DirectionTo(b), Span(-PI, PI)) * a.DistanceTo(b) * Span(.4 * bow, bow);
        var path = new Vector3[rows + 1];
        var radius = new float[rows + 1];
        for (int i = 0; i <= rows; i++)
        {
            float t = (float)i / rows;
            path[i] = a.Lerp(b, t) + bend * MathF.Sin(MathF.PI * t) + across * (.022f * a.DistanceTo(b) * MathF.Sin(9 * t) * t);
            radius[i] = Mathf.Lerp(r0, r1, MathF.Pow(t, .8f));
        }
        Tube(path, radius, hue, sides);
        return path;
    }

    // Leaves borrow the normal of the crown they belong to, so sunlight wraps
    // the whole plant instead of flickering between crossed cards. The inner and
    // lower sprays are darker because the rest of the crown hides the sky.
    private void Leaf(int tile, Color hue, Vector3 at, Vector3 face, Vector2 uv, float sway)
    {
        var reach = (at - _heart) / _girth;
        var normal = (reach.Normalized() * 1.25f + (face.Dot(reach) < 0 ? -face : face) * .75f).Normalized();
        float open = Mathf.Lerp(.36f, 1, Mathf.SmoothStep(.25f, 1.02f, reach.Length())) * Mathf.Lerp(.66f, 1.06f, Mathf.SmoothStep(-.8f, .7f, reach.Y));
        var tint = hue.SrgbToLinear() * open;
        tint.A = sway;
        _leaves.SetColor(tint);
        _leaves.SetNormal(normal);
        _leaves.SetUV((new Vector2(tile % 2, tile / 2) + new Vector2(Mathf.Clamp(uv.X, .004f, .996f), Mathf.Clamp(uv.Y, .004f, .996f))) * .5f);
        _leaves.AddVertex(at);
    }

    private void Panel(int tile, Color hue, Vector3 a0, Vector3 a1, Vector3 b0, Vector3 b1, float u0, float u1, float v0, float v1, float sway0, float sway1)
    {
        var face = (a1 - a0).Cross(b0 - a0).Normalized();
        Leaf(tile, hue, a0, face, new(u0, 1 - v0), sway0);
        Leaf(tile, hue, a1, face, new(u1, 1 - v0), sway0);
        Leaf(tile, hue, b0, face, new(u0, 1 - v1), sway1);
        Leaf(tile, hue, b0, face, new(u0, 1 - v1), sway1);
        Leaf(tile, hue, a1, face, new(u1, 1 - v0), sway0);
        Leaf(tile, hue, b1, face, new(u1, 1 - v1), sway1);
    }

    /// <summary>A spray folded along its stem and drooping towards the tip.</summary>
    private void Spray(int tile, Vector3 at, Vector3 reach, float width, Color hue, float droop, float roll)
    {
        var axis = reach.Normalized();
        var side = axis.Cross(Vector3.Up).Normalized().Rotated(axis, roll) * width;
        var lift = side.Cross(axis).Normalized() * width * .3f;
        Vector3 Stem(float t) => at + reach * t + Vector3.Down * (droop * reach.Length() * t * t);
        for (int i = 0; i < 2; i++)
        {
            float t0 = i * .5f, t1 = t0 + .5f;
            Vector3 a = Stem(t0), b = Stem(t1);
            Panel(tile, hue, a - side + lift, a, b - side + lift, b, 0, .5f, t0, t1, t0 * t0, t1 * t1);
            Panel(tile, hue, a, a + side + lift, b, b + side + lift, .5f, 1, t0, t1, t0 * t0, t1 * t1);
        }
    }

    private void Tree()
    {
        // An umbrella thorn: a short leaning trunk, forked low, holding a
        // broad flat crown that is open underneath.
        var bark = new Color("85684f");
        _heart = new(.35f, 3.35f, .1f);
        _girth = new(3.5f, 1.9f, 3.5f);
        Vector3[] trunk = [new(-.05f, -.75f, 0), new(0, -.1f, 0), new(.04f, .3f, .02f), new(.13f, .75f, .07f), new(.21f, 1.18f, .06f), new(.36f, 1.62f, .16f), new(.44f, 1.95f, .22f)];
        Tube(trunk, [.33f, .315f, .285f, .26f, .25f, .235f, .17f], bark, 13, .95f);
        for (int i = 0; i < 9; i++)
        {
            var ray = Around(i * Golden + .4f);
            var root = trunk[i < 4 ? 4 : 5] + Vector3.Up * Span(-.12, .2);
            float level = i % 3 == 0 ? .46f : 1;
            var elbow = root + ray * Span(.5, .95) * level + Vector3.Up * Span(.55, 1.0);
            var end = elbow + ray.Rotated(Vector3.Up, Span(-.5, .5)) * Span(.85, 1.6) * level + Vector3.Up * Span(.45, .95) * (1.5f - .5f * level);
            var lower = Bough(root, elbow, .135f, .092f, bark, 4, 7);
            var upper = Bough(lower[^1], end, .09f, .042f, bark, 4, 6);
            for (int j = 0; j < 6; j++)
            {
                var from = j < 2 ? lower[2 + j] : upper[j - 1];
                var outward = ray.Rotated(Vector3.Up, (j % 2 == 0 ? 1 : -1) * Span(.4, 1.5));
                var tip = from + outward * Span(.55, 1.25) + Vector3.Up * Span(.28, .8);
                var twig = Bough(from, tip, .034f, .011f, bark, 3, 4, .2f);
                var hue = new Color("6d7c3b").Lerp(new Color("a3a65a"), _rng.Randf());
                for (int k = 0; k < 9; k++)
                {
                    var base_ = twig[1 + k % 3];
                    var fan = outward.Rotated(Vector3.Up, (k - 4) * .62f + Span(-.3, .3));
                    var reach = (fan + Vector3.Up * Span(-.1, .62)).Normalized() * Span(.62, 1.12);
                    Spray(Acacia + k % 2, base_, reach, reach.Length() * .52f, hue.Lightened(Span(0, .1)), Span(.05, .28), Span(-.7, .7));
                }
            }
        }
    }

    private void Shrub()
    {
        _heart = new(0, .12f, 0);
        _girth = new(.78f, .92f, .78f);
        for (int i = 0; i < 24; i++)
        {
            var ray = Around(i * Golden);
            float lean = MathF.Sqrt((i + .5f) / 24);
            var root = ray * (.13f * lean) + Vector3.Down * .07f;
            var reach = (ray * lean * 1.12f + Vector3.Up * (1.08f - .62f * lean)).Normalized() * Span(.72, 1.06);
            var hue = new Color("80875a").Lerp(new Color("b3aa78"), _rng.Randf());
            if (i % 4 == 0) Bough(root, root + reach * .5f, .017f, .007f, new Color("7a6048"), 3, 5);
            Spray(Saltbush, root, reach, reach.Length() * .53f, hue, Span(.02, .18), Span(-1.2, 1.2));
        }
    }

    /// <summary>Thin grey stems fan out of one crown and carry small dusty
    /// leaves, so the sand shows through the foot of the bush.</summary>
    private void Creosote()
    {
        _heart = new(0, .55f, 0);
        _girth = new(1.05f, 1.0f, 1.05f);
        for (int i = 0; i < 15; i++)
        {
            float lean = MathF.Sqrt((i + .5f) / 15);
            var ray = Around(i * Golden);
            var root = ray * (.10f * lean) + Vector3.Down * .10f;
            var end = root + (ray * (.16f + .84f * lean) + Vector3.Up * (1.5f - .62f * lean)) * Span(.78, 1.08);
            var stem = Bough(root, end, .021f, .006f, new Color("6f6153"), 4, 3, .16f);
            for (int j = 0; j < 9; j++)
            {
                var hue = new Color("717848").Lerp(new Color("a59e68"), _rng.Randf());
                var fan = ray.Rotated(Vector3.Up, j * 2.1f + Span(-.5, .5));
                var reach = (fan * .8f + Vector3.Up * Span(.35, 1.1)).Normalized() * Span(.17, .34);
                Spray(Acacia + j % 2, stem[1 + j % 4], reach, reach.Length() * .50f, hue, Span(0, .12), Span(-1.1, 1.1));
            }
        }
    }

    /// <summary>Slender arching stems with drooping grey-green plumes. It lines
    /// dry riverbeds, where its roots reach the water below.</summary>
    private void Tamarisk()
    {
        _heart = new(0, 1.5f, 0);
        _girth = new(1.75f, 1.6f, 1.75f);
        for (int i = 0; i < 14; i++)
        {
            float lean = MathF.Sqrt((i + .5f) / 14);
            var ray = Around(i * Golden + .7f);
            var root = ray * (.22f * lean) + Vector3.Down * .15f;
            var end = root + (ray * (.25f + 1.05f * lean) + Vector3.Up * (2.95f - 1.35f * lean)) * Span(.82, 1.08);
            var stem = Bough(root, end, .042f, .009f, new Color("6b4c3c"), 5, 4, .12f);
            for (int j = 0; j < 13; j++)
            {
                var hue = new Color("7d8a62").Lerp(new Color("abb08a"), _rng.Randf());
                var fan = ray.Rotated(Vector3.Up, j * 2.4f + Span(-.4, .4));
                var reach = (fan + Vector3.Up * Span(.1, 1.1)).Normalized() * Span(.5, .95);
                Spray(Frond, stem[1 + j % 5], reach, reach.Length() * .24f, hue, Span(.25, .7), Span(-1.1, 1.1));
            }
        }
    }

    /// <summary>A dead shrub: the wind has taken the bark, the twigs and one side.</summary>
    private void Snag()
    {
        var bleached = new Color("a08c74");
        for (int i = 0; i < 7; i++)
        {
            var ray = Around(i * .62f + Span(-.2, .2));
            var root = ray * .05f + Vector3.Down * .14f;
            var elbow = root + ray * Span(.25, .55) + Vector3.Up * Span(.28, .6);
            var end = elbow + ray.Rotated(Vector3.Up, Span(-.8, .8)) * Span(.3, .75) + Vector3.Up * Span(-.05, .55);
            var limb = Bough(root, elbow, .052f, .031f, bleached, 3, 5, .2f);
            var tip = Bough(limb[^1], end, .030f, .008f, bleached.Lightened(.12f), 3, 4, .3f);
            for (int j = 0; j < 2; j++)
                Bough(tip[1 + j], tip[1 + j] + ray.Rotated(Vector3.Up, j == 0 ? .9f : -1.1f) * Span(.15, .4) + Vector3.Up * Span(.05, .3), .013f, .004f, bleached.Lightened(.2f), 2, 3, .3f);
        }
    }

    private void Palm()
    {
        // The stem leans, then straightens under the weight of the crown.
        var bend = new Vector3(.69f, 0, -.38f);
        Vector3 Stem(float t) => bend * (t * t * (1.6f - .6f * t)) + Vector3.Up * (t * (float)HEIGHT);
        float Girth(float t) => .155f + .11f * MathF.Pow(1 - t, 5) + .05f * Mathf.SmoothStep(.8f, 1, t);
        var fibre = new Color("8d6d4e");
        var path = new Vector3[15];
        var radius = new float[15];
        for (int i = 0; i < path.Length; i++)
        {
            float t = i / 13f - 1f / 13;
            path[i] = Stem(Max(0, t)) + Vector3.Down * (i == 0 ? .8f : 0);
            radius[i] = Girth(Max(0, t));
        }
        Tube(path, radius, fibre.Darkened(.3f), 12, .35f);
        // Cut leaf bases wrap the stem in a spiral. Weather wears the oldest
        // to a low rib and the newest still stand clear of the fibre.
        for (int i = 0; i < 150; i++)
        {
            float t = (i + 1) / 152f, fresh = Mathf.SmoothStep(.45f, 1, t);
            var ray = Around(i * Golden);
            var side = ray.Cross(Vector3.Up);
            float r = Girth(t), w = r * .54f;
            var foot = Stem(t) + ray * r * .93f;
            var lip = foot + Vector3.Up * Span(.082, .115) + ray * (.026f + .062f * fresh) * Span(.7, 1.25);
            var tint = fibre.Lerp(new Color("b3936a"), fresh * .6f).Darkened(Span(0, .3)).SrgbToLinear();
            Vector3[] corner = [foot - side * w, foot + side * w, lip - side * w * .56f, lip + side * w * .56f, Stem(Min(1, t + .017f)) + ray * r * .8f];
            foreach (var (a, b, c) in new[] { (0, 1, 2), (2, 1, 3), (2, 3, 4), (0, 2, 4), (1, 4, 3) })
            {
                var normal = (corner[b] - corner[a]).Cross(corner[c] - corner[a]).Normalized();
                if (normal.Dot(ray + Vector3.Up * .2f) < 0) normal = -normal;
                foreach (int k in new[] { a, b, c })
                {
                    _wood.SetNormal(normal);
                    _wood.SetColor(new Color(tint * (k < 2 ? .42f : 1), 1));
                    _wood.SetUV(new Vector2(.3f * k + i * .37f, corner[k].Y * 1.6f));
                    _wood.AddVertex(corner[k]);
                }
            }
        }
        var top = Stem(1) + Vector3.Up * .06f;
        _heart = top + Vector3.Down * .35f;
        _girth = new(2.7f, 1.9f, 2.7f);
        for (int i = 0; i < 40; i++)
        {
            // Old leaves hang against the stem, new ones stand upright.
            float age = 1 - i / 39f;
            bool dead = i < 8;
            var ray = Around(i * Golden + .3f);
            var side = ray.Cross(Vector3.Up);
            float length = Span(2.75, 3.45) * (dead ? .74f : 1 - .3f * MathF.Pow(1 - age, 3));
            float rise = Mathf.Lerp(1.28f, dead ? -1.05f : -.28f, MathF.Pow(age, .72f)), sag = dead ? .35f : Span(1.0, 1.55) * (.55f + .45f * age);
            var hue = dead ? new Color("b48a56").Darkened(Span(0, .32)) : new Color("5f7440").Lerp(new Color("96a05a"), _rng.Randf());
            var foot = top + ray * .1f + Vector3.Down * (.62f * age);
            float roll = Span(-.55, .55);
            var last = foot;
            var ribs = new Vector3[4];
            ribs[0] = foot - ray * .05f;
            Vector3 l0 = default, r0 = default;
            const int Rows = 9;
            for (int j = 0; j <= Rows; j++)
            {
                float t = (float)j / Rows, pitch = rise - sag * MathF.Pow(t, 1.5f);
                var axis = ray * MathF.Cos(pitch) + Vector3.Up * MathF.Sin(pitch);
                if (j > 0) last += axis * (length / Rows);
                if (j is > 0 and < 4) ribs[j] = last;
                var across = side.Rotated(axis, roll * t);
                var up = across.Cross(axis);
                // The two ranks fold upwards at the base and lie open near the tip.
                float fold = dead ? -.5f : Mathf.Lerp(.72f, .05f, t), half = dead ? .5f : .62f;
                var left = last + (across * -MathF.Cos(fold) + up * MathF.Sin(fold)) * half;
                var right = last + (across * MathF.Cos(fold) + up * MathF.Sin(fold)) * half;
                if (j > 0)
                {
                    float v0 = (float)(j - 1) / Rows;
                    Panel(Frond, hue, l0, _stem, left, last, 0, .5f, v0, t, v0 * v0, t * t);
                    Panel(Frond, hue, _stem, r0, last, right, .5f, 1, v0, t, v0 * v0, t * t);
                }
                (l0, r0, _stem) = (left, right, last);
            }
            if (!dead) Tube(ribs, [.046f, .03f, .021f, .013f], new Color("a9a05c"), 4);
        }
        for (int i = 0; i < 4; i++)
        {
            // Date clusters arch out below the green leaves.
            var ray = Around(i * 1.71f + .8f);
            var hang = top + ray * .62f + Vector3.Down * .42f;
            Tube([top + ray * .12f + Vector3.Down * .3f, top + ray * .42f + Vector3.Down * .2f, hang], [.022f, .018f, .014f], new Color("c98f3c"), 4);
            for (int j = 0; j < 9; j++)
            {
                var spread = Around(j * Golden) * Span(.05, .19);
                Tube([hang, hang + spread + Vector3.Down * .22f, hang + spread * 1.25f + Vector3.Down * Span(.45, .72)], [.012f, .024f, .02f], new Color("c4722a").Darkened(Span(0, .35)), 4);
            }
        }
    }

    private Vector3 _stem;
}
