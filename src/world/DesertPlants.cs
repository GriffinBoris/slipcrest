using Godot;
using Slipcrest.World;
using static System.Math;
using GDict = Godot.Collections.Dictionary;

namespace Slipcrest.Runtime;

public partial class DesertPlants : RefCounted
{
    // Shared, seeded meshes. Bark and foliage batch independently, so only
    // the leaves need a two-sided alpha test in the shadow pass.
    public const double HEIGHT = 7.6;
    // The number of each far form in stand_forms.gdshaderinc.
    internal static int Form(string kind) => kind switch
    {
        "palm" => 6, "tree" => 7, "bush" => 10, "creosote" => 11, "snag" => 12, "tamarisk" => 19,
        "creosote_low" => 20, "creosote_old" => 21, "snag_low" => 22, "tamarisk_old" => 23, "sage" => 24, _ => 0
    };
    // Where the mesh of a landmark plant hands over to it, in metres.
    internal static float Near(string kind) => kind switch { "palm" or "tree" => 60, "bush" => 36, _ => 0 };
    // Layers of foliage.png.
    private const int Acacia = 0, CreosoteSprig = 1, Saltbush = 2, Frond = 3, Plume = 4, SageSprig = 5;
    private const float Golden = 2.39996f, Pi = Mathf.Pi;
    // Alpha marks the cut leaf bases of a palm, which are fibre instead of bark.
    private const float Bark = 0, Fibre = 1;
    public static GDict meshes = new();
    private readonly PlantSkin _wood, _leaves;

    public DesertPlants() : this("") { }

    private DesertPlants(string kind)
    {
        int seed = 8103 + 977 * Form(kind);
        (_wood, _leaves) = (new(seed), new(seed + 1));
    }

    private static readonly string[] Kinds = ["palm", "tree", "bush", "creosote", "creosote_low", "creosote_old",
        "snag", "snag_low", "tamarisk", "tamarisk_old", "sage"];
    private static Dictionary<string, Task<DesertPlants>>? _nursery;

    // The first plant starts all of them, since each grows on its own.
    public static ArrayMesh plant(string kind)
    {
        _nursery ??= Kinds.ToDictionary(k => k, k => { var seed = new DesertPlants(k); return Task.Run(() => seed.Grow(k)); });
        if (!meshes.ContainsKey(kind)) meshes[kind] = _nursery[kind].Result.Build(kind);
        return meshes[kind].As<ArrayMesh>();
    }

    private DesertPlants Grow(string kind)
    {
        // Points deep under the leaves keep this share of their colour.
        float dark = .16f;
        switch (kind)
        {
            case "tree": Tree(); break;
            case "bush": Shrub(); dark = .22f; break;
            case "palm": Palm(); dark = .34f; break;
            case "creosote": Creosote(1.42f, 1.0f, 30, 11, 0); break;
            case "creosote_low": Creosote(.88f, 1.32f, 34, 10, .34f); break;
            case "creosote_old": Creosote(1.78f, .92f, 23, 11, .12f); break;
            case "tamarisk": Tamarisk(2.75f, 1.30f, 17); break;
            case "tamarisk_old": Tamarisk(3.35f, 1.72f, 12); break;
            case "sage": Sage(); dark = .24f; break;
            case "snag": Snag(1, 8); return this;
            case "snag_low": Snag(.55f, 6); return this;
        }
        var shade = _leaves.Shade();
        _wood.Tint(shade, .50f);
        _leaves.Tint(shade, dark);
        return this;
    }

    private ArrayMesh Build(string kind)
    {
        var bark = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/bark.gdshader") };
        bark.SetShaderParameter("estuary_map", GroundMaterial.COAST);
        bark.SetShaderParameter("plant", Form(kind));
        var mesh = _wood.Commit(new(), bark);
        if (_leaves.Count == 0) return mesh;
        var foliage = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/foliage.gdshader") };
        foliage.SetShaderParameter("sprays", GD.Load<TextureLayered>("res://assets/ground/foliage.png"));
        foliage.SetShaderParameter("spray_form", GD.Load<TextureLayered>("res://assets/ground/foliage_form.png"));
        foliage.SetShaderParameter("plant", Form(kind));
        return _leaves.Commit(mesh, foliage);
    }

    private float Span(float low, float high) => _leaves.Range(low, high);
    private static Vector3 Around(float angle) => PlantSkin.Direction(angle);
    private static Color Paint(string hue) => new Color(hue).SrgbToLinear();
    private Color Blend(Color a, Color b) => a.Lerp(b, Span(0, 1)) * Span(.88f, 1.12f);

    private void Stem(ReadOnlySpan<Vector3> path, float r0, float r1, Color hue, int sides, float coat = Bark) =>
        _wood.Stem(path, r0, r1, sides, new(hue, coat), 0, 1);

    /// <summary>A limb that sags or bows between its ends, rather than a straight rod.</summary>
    private Vector3[] Bough(Vector3 a, Vector3 b, float r0, float r1, Color hue, int rows, int sides, float bow = .13f)
    {
        var across = a.DirectionTo(b).Cross(Vector3.Up).Normalized();
        var bend = across.Rotated(a.DirectionTo(b), Span(-Pi, Pi)) * a.DistanceTo(b) * Span(.4f * bow, bow);
        var path = new Vector3[rows + 1];
        for (int i = 0; i <= rows; i++)
        {
            float t = (float)i / rows;
            path[i] = a.Lerp(b, t) + bend * MathF.Sin(Pi * t) + across * (.03f * a.DistanceTo(b) * MathF.Sin(9 * t) * t);
        }
        Stem(path, r0, r1, hue, sides);
        return path;
    }

    private static Vector3 On(Vector3[] path, float t)
    {
        float f = Mathf.Clamp(t, 0, .9999f) * (path.Length - 1);
        return path[(int)f].Lerp(path[(int)f + 1], f % 1);
    }

    private void Tree()
    {
        // An umbrella thorn: a short leaning trunk, forked low, holding a
        // broad flat crown that is open underneath.
        Color bark = Paint("7d6854"), sand = new(.30f, .20f, .115f, .55f);
        Vector3 Trunk(float h) => new(.36f * MathF.Pow(Max(0, h) / 1.62f, 1.3f) + .02f * MathF.Sin(4 * h), h, .16f * Max(0, h) / 1.62f + .03f * MathF.Sin(3 * h));
        _wood.Bole(Trunk, y => Mathf.Lerp(.262f, .205f, Mathf.Clamp(y / 1.6f, 0, 1)), [-.75f, -.2f, -.04f, .03f, .09f, .16f, .25f, .37f, .52f, .72f, .95f, 1.2f, 1.45f, 1.7f, 1.95f],
            6, .62f, new(bark, Bark), 0, 1, new(0, 0, 0, 0), sand);
        for (int k = _wood.Count - 45; k < _wood.Count; k++) _wood.Move(k, _wood.At(k).Lerp(Trunk(2.05f), .8f));
        for (int i = 0; i < 9; i++)
        {
            var ray = Around(i * Golden + .4f);
            float level = i % 3 == 0 ? .46f : 1;
            var root = Trunk(Span(1.25f, 1.8f));
            var elbow = root + ray * Span(.5f, .95f) * level + Vector3.Up * Span(.55f, 1);
            var end = elbow + ray.Rotated(Vector3.Up, Span(-.5f, .5f)) * Span(.9f, 1.65f) * level + Vector3.Up * Span(.45f, .95f) * (1.5f - .5f * level);
            var lower = Bough(root, elbow, .125f, .085f, bark, 4, 8);
            var upper = Bough(lower[^1], end, .085f, .032f, bark, 5, 6);
            for (int j = 0; j < 10; j++)
            {
                var from = j < 2 ? lower[2 + j] : On(upper, .15f + .85f * (j - 2) / 7f);
                var outward = ray.Rotated(Vector3.Up, (j % 2 == 0 ? 1 : -1) * Span(.3f, 1.5f));
                var tip = from + outward * Span(.5f, 1.2f) + Vector3.Up * Span(.28f, .75f);
                var twig = Bough(from, tip, .026f, .007f, bark * .85f, 3, 4, .2f);
                var hue = Blend(Paint("5b6a35"), Paint("7f8449"));
                for (int k = 0; k < 9; k++)
                {
                    var at = On(twig, .30f + .085f * k);
                    var reach = (outward.Rotated(Vector3.Up, (k - 4) * .8f + Span(-.4f, .4f)) + Vector3.Up * Span(-.05f, .55f)).Normalized() * Span(.50f, .86f);
                    // The crown spreads in flat tiers that face the sky.
                    var normal = (Vector3.Up * 1.1f + (at - new Vector3(.35f, 2.6f, .1f)) * .35f).Normalized();
                    _leaves.Spray(at, reach, reach.Length() * .98f, Span(-.5f, .5f), k % 3 == 0 ? 0 : Span(-.1f, .3f), Span(.02f, .22f), normal, Acacia, hue * Span(.9f, 1.1f), k % 3 == 0 ? 1 : 2);
                }
            }
        }
    }

    /// <summary>Saltbush: a dense grey dome in which every shoot starts at the
    /// ground, so the wood only shows between the leaves.</summary>
    private void Shrub()
    {
        for (int i = 0; i < 96; i++)
        {
            float lean = MathF.Sqrt((i + .5f) / 96), inner = i % 3 == 0 ? .55f : 1;
            var ray = Around(i * Golden + Span(-.2f, .2f));
            var root = ray * (.16f * lean) + Vector3.Down * .06f;
            var way = (ray * lean * 1.18f + Vector3.Up * (1.08f - .58f * lean) + new Vector3(Span(-.12f, .12f), 0, Span(-.12f, .12f))).Normalized();
            var foot = root + way * Span(.14f, .48f) * inner;
            // Upright shoots face outward and close the gaps between the others.
            if (i % 3 == 1) (foot, way) = (ray * Span(.35f, .62f) * lean, (ray * Span(.1f, .5f) + Vector3.Up).Normalized());
            Bough(root, foot + way * .14f, .012f, .004f, Paint("7a6048"), 3, 4, .2f);
            float size = Span(.30f, .48f);
            _leaves.Spray(foot, way * size, size * .92f, i % 3 == 1 ? Span(-.4f, .4f) : Span(-1.4f, 1.4f), Span(.05f, .35f), Span(.02f, .16f), (way + Vector3.Up * .3f).Normalized(), Saltbush,
                Blend(Paint("6f7650"), Paint("958e64")));
        }
    }

    /// <summary>Thin grey stems fan out of one crown and carry small dusty
    /// leaves, so the sand shows through the foot of the bush. The wind has
    /// pushed the crown to one side by `skew`.</summary>
    private void Creosote(float tall, float wide, int stems, int sprigs, float skew)
    {
        var lee = Around(.7f) * skew;
        for (int i = 0; i < stems; i++)
        {
            float lean = MathF.Sqrt((i + .5f) / stems), vigour = Span(.62f, 1.12f);
            var ray = Around(i * Golden + Span(-.35f, .35f));
            var root = ray * (.16f * lean) + Vector3.Down * .10f;
            var end = root + (ray * (.10f + .92f * wide * lean) + lee + Vector3.Up * tall * (1.05f - .48f * lean * lean)) * vigour;
            var hue = Paint("8a7d6f") * Span(.75f, 1.15f);
            var stem = Bough(root, end, .015f, .004f, hue, 5, 4, .20f);
            var outward = (ray + Vector3.Up * .4f).Normalized();
            // Old wood in the middle of the bush has lost its leaves.
            bool bare = i % 9 == 4;
            for (int j = 0; j < sprigs; j++)
            {
                float t = .36f + .64f * (j + Span(.1f, .9f)) / sprigs;
                var from = On(stem, t);
                var fan = ray.Rotated(Vector3.Up, j * 2.3f + Span(-.6f, .6f));
                var reach = (fan * Span(.5f, 1) + outward * .45f + Vector3.Up * Span(.25f, .95f)).Normalized() * Span(.17f, .33f) * (1.15f - .3f * t);
                if (bare || j % 3 == 0) Bough(from, from + reach * (bare ? .9f : .5f), .005f, .0016f, hue, 2, 3, .2f);
                if (bare) continue;
                _leaves.Spray(from, reach, reach.Length() * 1.05f, Span(-1.3f, 1.3f), Span(-.3f, .4f), Span(0, .16f), (reach.Normalized() * .7f + outward).Normalized(), CreosoteSprig,
                    Blend(Paint("55602f"), Paint("7f7d42")), j % 2 + 1);
            }
        }
    }

    /// <summary>Slender arching stems with drooping grey-green plumes. It lines
    /// dry riverbeds, where its roots reach the water below.</summary>
    private void Tamarisk(float tall, float wide, int stems)
    {
        for (int i = 0; i < stems; i++)
        {
            float lean = MathF.Sqrt((i + .5f) / stems), vigour = Span(.70f, 1.10f);
            var ray = Around(i * Golden + .7f + Span(-.3f, .3f));
            var root = ray * (.26f * lean) + Vector3.Down * .15f;
            var end = root + (ray * (.12f + wide * lean) + Vector3.Up * tall * (1.02f - .46f * lean)) * vigour;
            var hue = Paint("7d5a49") * Span(.8f, 1.2f);
            var stem = Bough(root, end, .034f * tall / 2.75f, .006f, hue, 6, 5, .16f);
            for (int j = 0; j < 15; j++)
            {
                float t = .24f + .76f * (j + Span(.1f, .9f)) / 15;
                var from = On(stem, t);
                var fan = ray.Rotated(Vector3.Up, j * 2.4f + Span(-.5f, .5f));
                var reach = (fan + ray * .25f + Vector3.Up * Span(.15f, 1.25f)).Normalized() * Span(.55f, 1.0f) * (1.12f - .3f * t);
                if (j % 3 == 0) Bough(from, from + reach * .5f, .008f, .002f, hue, 2, 3, .2f);
                var tint = Blend(Paint("64714c"), Paint("848c66"));
                // Two plumes cross at each twig, so it has body from every side.
                float roll = Span(-1.4f, 1.4f), droop = Span(.18f, .55f);
                var normal = (reach.Normalized() + ray * .5f + Vector3.Up * .3f).Normalized();
                _leaves.Spray(from, reach, reach.Length() * .92f, roll, Span(.1f, .5f), droop, normal, Plume, tint);
                _leaves.Spray(from, reach * .85f + fan.Rotated(Vector3.Up, .6f) * .1f, reach.Length() * .85f, roll + 1.5f, 0, droop, normal, Plume, tint * .92f);
            }
        }
    }

    /// <summary>Sagebrush: a low silver cushion on short twisted wood.</summary>
    private void Sage()
    {
        for (int i = 0; i < 42; i++)
        {
            float lean = MathF.Sqrt((i + .5f) / 42);
            var ray = Around(i * Golden + Span(-.25f, .25f));
            var root = ray * (.09f * lean) + Vector3.Down * .07f;
            var way = (ray * lean + Vector3.Up * (1.0f - .55f * lean)).Normalized();
            var foot = root + way * Span(.14f, .30f);
            if (i % 3 == 1) (foot, way) = (ray * Span(.18f, .34f) * lean, (ray * Span(.1f, .5f) + Vector3.Up).Normalized());
            Bough(root, foot + way * .1f, .013f, .004f, Paint("5f5348"), 3, 4, .3f);
            float size = Span(.30f, .46f);
            _leaves.Spray(foot, way * size, size * 1.05f, i % 3 == 1 ? Span(-.4f, .4f) : Span(-1.4f, 1.4f), Span(-.3f, .3f), Span(0, .14f), (way + Vector3.Up * .35f).Normalized(), SageSprig,
                Blend(Paint("717a64"), Paint("92967c")));
        }
    }

    /// <summary>A dead shrub: the wind has taken the bark, the twigs and one side.</summary>
    private void Snag(float rise, int limbs)
    {
        var bleached = Paint("9a8a76");
        for (int i = 0; i < limbs; i++)
        {
            var ray = Around(i * .62f + Span(-.25f, .25f));
            var root = ray * .05f + Vector3.Down * .14f;
            var elbow = root + ray * Span(.25f, .55f) + Vector3.Up * Span(.28f, .6f) * rise;
            var end = elbow + ray.Rotated(Vector3.Up, Span(-.8f, .8f)) * Span(.3f, .75f) + Vector3.Up * Span(-.05f, .55f) * rise;
            var limb = Bough(root, elbow, .046f, .026f, bleached * Span(.8f, 1.1f), 4, 7, .22f);
            var tip = Bough(limb[^1], end, .025f, .005f, bleached * 1.12f, 4, 5, .3f);
            for (int j = 0; j < 5; j++)
            {
                var from = On(tip, .1f + .19f * j);
                var fork = Bough(from, from + ray.Rotated(Vector3.Up, (j % 2 == 0 ? 1 : -1) * Span(.5f, 1.3f)) * Span(.14f, .42f) + Vector3.Up * Span(-.04f, .28f), .009f, .002f, bleached * 1.2f, 3, 4, .35f);
                for (int k = 0; k < 2; k++)
                    Bough(fork[1 + k], fork[1 + k] + ray.Rotated(Vector3.Up, Span(-2, 2)) * Span(.05f, .16f) + Vector3.Up * Span(0, .12f), .0035f, .001f, bleached * 1.2f, 2, 3, .3f);
            }
        }
    }

    private void Palm()
    {
        // The stem leans, then straightens under the weight of the crown. A mat
        // of roots swells its foot.
        var bend = new Vector3(.69f, 0, -.38f);
        Vector3 Stem(float t) => bend * (t * t * (1.6f - .6f * t)) + Vector3.Up * (t * (float)HEIGHT);
        float Girth(float t) => .150f + .11f * MathF.Pow(1 - t, 5) + .055f * Mathf.SmoothStep(.8f, 1, t);
        var fibre = Paint("8d7356");
        float[] heights = [-.8f, -.2f, -.04f, .04f, .12f, .22f, .36f, .6f, .95f, 1.4f, 2, 2.7f, 3.5f, 4.4f, 5.3f, 6.2f, 7, 7.55f];
        _wood.Bole(y => y < 0 ? Vector3.Up * y : Stem(y / (float)HEIGHT), y => Girth(Max(0, y) / (float)HEIGHT) * .94f, heights, 9, .07f,
            new(fibre * .42f, 1), 0, 1, new(0, 0, 0, 0), new(.26f, .17f, .10f, .5f));
        // Cut leaf bases clasp the stem in a spiral. Weather wears the oldest
        // to a low rib and the newest still stand clear of the fibre.
        const int boots = 330;
        for (int i = 0; i < boots; i++)
        {
            float t = .004f + .996f * (i + 1f) / boots, fresh = Mathf.SmoothStep(.35f, 1, t);
            var ray = Around(i * Golden);
            var side = ray.Cross(Vector3.Up);
            float r = Girth(t), w = r * Span(.40f, .52f), h = Span(.13f, .19f), stand = Mathf.Lerp(.030f, .078f, fresh) * Span(.6f, 1.3f);
            var tint = (fibre.Lerp(Paint("b3936a"), fresh * .55f) * Span(.55f, 1.08f)) with { A = Fibre };
            Vector3 On(float up, float out_, float across) => Stem(Min(1, t + up / (float)HEIGHT)) + ray * (MathF.Sqrt(Max(0, r * r - across * across)) + out_) + side * across;
            // Two cheeks meet in a keel, and the flat cut on top faces the sky.
            Vector3[] corner = [On(0, -.01f, -w), On(-.02f, .008f, 0), On(0, -.01f, w), On(h, stand * .55f, -w * .62f), On(h * 1.04f, stand, 0), On(h, stand * .55f, w * .62f), On(h * 1.15f, -.02f, 0)];
            foreach (var (a, b, c) in new[] { (0, 1, 3), (3, 1, 4), (1, 2, 4), (4, 2, 5), (3, 4, 6), (4, 5, 6) })
            {
                var normal = (corner[b] - corner[a]).Cross(corner[c] - corner[a]).Normalized();
                bool flip = normal.Dot(ray + Vector3.Up * .2f) < 0;
                int first = _wood.Count;
                foreach (int k in new[] { a, b, c })
                    _wood.Point(corner[k], flip ? -normal : normal, new(.22f * k + i * .37f, corner[k].Y * 1.6f), 0, 0, new(tint * (k < 3 ? .30f : k == 6 ? .55f : 1), Fibre));
                if (flip) _wood.Triangle(first, first + 1, first + 2);
                else _wood.Triangle(first, first + 2, first + 1);
            }
        }
        var top = Stem(1) + Vector3.Up * .06f;
        for (int i = 0; i < 46; i++)
        {
            // Old leaves hang against the stem, new ones stand upright.
            float age = 1 - i / 45f;
            bool dead = i < 10;
            var ray = Around(i * Golden + .3f);
            float length = Span(2.6f, 3.4f) * (dead ? .74f : 1 - .3f * MathF.Pow(1 - age, 3));
            float rise = Mathf.Lerp(1.28f, dead ? -1.12f : -.30f, MathF.Pow(age, .72f)), sag = dead ? .35f : Span(.95f, 1.6f) * (.55f + .45f * age);
            var hue = dead ? Paint("a88050") * Span(.55f, 1) : Blend(Paint("4f6335"), Paint("7f8b47"));
            Leaf(top + ray * .1f + Vector3.Down * (.62f * age), ray, length, rise, sag, dead, hue, top + Vector3.Down * .35f);
        }
        for (int i = 0; i < 4; i++)
        {
            // Date clusters arch out below the green leaves.
            var ray = Around(i * 1.71f + .8f);
            var hang = top + ray * .62f + Vector3.Down * .42f;
            this.Stem([top + ray * .12f + Vector3.Down * .3f, top + ray * .42f + Vector3.Down * .2f, hang], .022f, .014f, Paint("c98f3c"), 4, Fibre);
            for (int j = 0; j < 16; j++)
            {
                var spread = Around(j * Golden) * Span(.03f, .20f);
                this.Stem([hang, hang + spread + Vector3.Down * .22f, hang + spread * 1.25f + Vector3.Down * Span(.40f, .72f)], .009f, .017f, Paint("b8692c") * Span(.5f, 1.1f), 4, Fibre);
            }
        }
    }

    /// <summary>A palm leaf: two ranks of leaflets that fold upwards at the base
    /// of the rib and lie open near its tip.</summary>
    private void Leaf(Vector3 foot, Vector3 ray, float length, float rise, float sag, bool dead, Color hue, Vector3 heart)
    {
        const int rows = 9;
        var side = ray.Cross(Vector3.Up);
        float roll = Span(-.55f, .55f), half = dead ? .5f : .62f;
        var rib = new Vector3[4];
        rib[0] = foot - ray * .05f;
        var at = foot;
        for (int j = 0; j <= rows; j++)
        {
            float t = (float)j / rows, pitch = rise - sag * MathF.Pow(t, 1.5f);
            var axis = ray * MathF.Cos(pitch) + Vector3.Up * MathF.Sin(pitch);
            if (j > 0) at += axis * (length / rows);
            if (j is > 0 and < 4) rib[j] = at;
            var across = side.Rotated(axis, roll * t);
            var up = across.Cross(axis);
            float fold = dead ? -.5f : Mathf.Lerp(.72f, .05f, t);
            var normal = ((at - heart).Normalized() * .6f + (up.Y < 0 ? -up : up)).Normalized();
            for (int k = -1; k <= 1; k++)
            {
                int id = _leaves.Point(at + across * (k * MathF.Cos(fold) * half) + up * (Abs(k) * MathF.Sin(fold) * half), (normal + across * (.4f * k)).Normalized(),
                    new(.5f + .5f * k, 1 - t), Frond, t * t, hue);
                if (j > 0 && k > -1) _leaves.Quad(id - 4, id - 3, id - 1, id);
            }
        }
        _leaves.Shadow(foot.Lerp(at, .5f), length * .5f);
        if (!dead) Stem(rib, .044f, .012f, Paint("a9a05c"), 5, Fibre);
    }
}
