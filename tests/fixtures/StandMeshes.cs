using Godot;
using Slipcrest.World;
using static System.MathF;

namespace Slipcrest.Rendering.Terrain;

/// <summary>Six reusable, metre-scale coastal tree forms, the plants under them, and what
/// is left of a tree that breaks. tools/stand_bake.gd draws the far form of each tree and
/// plant from these meshes.</summary>
internal sealed class StandMeshes
{
    // Layers of sprigs.png, and the codes of the surfaces without a spray.
    private const int Spruce = 0, Broad = 2, Fern = 7, AlderBark = -1, PineBark = -2, Blade = -3, Wood = -4;
    private readonly PlantSkin _skin;
    private readonly int _variant;
    private readonly bool _pine, _light;
    private int _sprays;

    private StandMeshes(int variant, bool light = false)
    {
        _variant = variant;
        _pine = variant < 3;
        _light = light;
        _skin = new(60154 + 374 * variant);
    }

    private float Range(float start, float end) => _skin.Range(start, end);
    private static Vector3 Direction(float a) => PlantSkin.Direction(a);
    private ArrayMesh Build(float dark)
    {
        _skin.Tint(_skin.Shade(), dark);
        return _skin.Commit(new());
    }

    private Color Bark => _pine ? new(.108f, .074f, .052f) : new(.176f, .156f, .124f);
    private int Coat => _pine ? PineBark : AlderBark;
    // The light form of a tree is the same one with its thick limbs only.
    private void Stem(ReadOnlySpan<Vector3> path, float radius, float tip, int sides, float shade = 1)
    {
        if (_light && radius < .05f) return;
        _skin.Stem(path, radius, tip, _light ? 5 : sides, Bark * shade, Coat, _pine ? 2 : 1);
    }

    // Damp earth and moss creep up from the woodland floor.
    private int Sides => _light ? 11 : 44;
    private void Bole(Func<float, Vector3> center, ReadOnlySpan<float> heights, float radius, float tip, float length)
    {
        var rows = heights.ToArray();
        if (_light) rows = [.. rows.Where((_, i) => i % 3 == 0 || i == rows.Length - 1)];
        _skin.Bole(center, y => Mathf.Lerp(radius, tip, Mathf.Clamp(y / length, 0, 1)), rows, _skin.Pick(5, 8), .92f, Bark, Coat, _pine ? 2 : 1,
            new(.066f, .080f, .024f, .62f), new(.046f, .036f, .024f, .72f), Sides);
    }

    // One flat spray of the light form stands for a few of the other one.
    private void Spray(Vector3 root, Vector3 reach, float width, float roll, float fold, float droop, Vector3 normal, int layer, Color tint, int rows = 2)
    {
        int few = _pine ? 3 : 4;
        if (!_light) _skin.Spray(root, reach, width, roll, fold, droop, normal, layer, tint, rows);
        else if (_sprays++ % few == 0) _skin.Spray(root - reach * .2f, reach * 1.4f, width * (.5f + .4f * few), roll, 0, droop, normal, layer, tint, 1);
    }

    private void Conifer()
    {
        var lean = Direction(.89f * _variant) * Range(.46f, 1.38f);
        Vector3 Center(float h)
        {
            float t = h / 16.4f;
            return Vector3.Up * h + lean * (t * t) + new Vector3(.29f * Sin(7 * t), 0, .29f * Sin(5 * t)) * t;
        }
        Bole(Center, [-.55f, -.16f, -.03f, .04f, .10f, .17f, .26f, .37f, .52f, .72f, 1, 1.4f, 1.9f, 2.6f, 3.5f, 4.6f, 5.9f, 7.4f, 9, 10.8f, 12.7f, 14.6f, 16.2f], .222f, .018f, 16.4f);
        float phase = Range(0, Tau), skirt = 2.5f + _variant * 1.39f;
        for (int j = 0; j < 19; j++)
        {
            float height = 1.75f + .775f * j, whorl = Range(.78f, 1.12f);
            phase += Range(1.84f, 2.58f);
            int count = _skin.Pick(4, 7);
            for (int k = 0; k < count; k++)
            {
                float y = height + Range(-.27f, .27f), t = Mathf.Clamp((y - skirt) / (16.7f - skirt), 0, 1);
                var dir = Direction(phase + (k + Range(-.3f, .3f)) * Tau / count);
                var root = Center(y);
                // Snow load and age draw the lower limbs down, and their tips turn
                // up to the light. The crown tapers to one leader.
                float reach = (.16f + 3.25f * Pow(1 - t, .86f)) * Range(.70f, 1.16f) * whorl;
                if (y < skirt + Range(-.9f, 1.2f) || j < 14 && Range(0, 1) < .06f)
                {
                    if (k > 2) continue;
                    // Dead wood: thin, brittle and broken off.
                    float left = Range(.25f, 1.25f);
                    var end = root + dir * left + Vector3.Up * Range(-.42f, .02f) * left;
                    var knee = root.Lerp(end, .55f) + Vector3.Up * Range(.02f, .10f);
                    Stem([root, knee, end], .019f, .004f, 4, .8f);
                    Stem([knee, knee + (dir + Direction(Range(0, Tau)) * .9f) * Range(.12f, .35f) + Vector3.Down * .08f], .007f, .002f, 3, .8f);
                    continue;
                }
                float rise = Mathf.Lerp(-.12f, .85f, t * t) + Range(-.10f, .10f), sag = Mathf.Lerp(-.52f, -.10f, t) + Range(-.12f, .08f);
                Vector3 Limb(float s) => root + (dir * s + Vector3.Up * (rise * s + sag * s * s + .30f * (1 - t) * s * s * s)) * reach;
                Stem([root, Limb(.33f), Limb(.67f), Limb(.96f)], .036f * whorl * (1 - .6f * t), .005f, 4, .85f);
                float warm = Range(.80f, 1.22f), lit = Range(.84f, 1.18f);
                var green = new Color(.070f * warm, .116f, .047f) * lit;
                var side = Vector3.Up.Cross(dir);
                int pairs = System.Math.Max(3, (int)Round(reach / .27f));
                for (int l = 0; l <= pairs; l++)
                {
                    bool last = l == pairs;
                    float s = last ? .80f : .20f + .72f * (l + Range(.2f, .8f)) / pairs;
                    int sign = l % 2 == 0 ? 1 : -1;
                    var at = Limb(s);
                    var ahead = (Limb(s + .05f) - at).Normalized();
                    var heading = last ? ahead : (ahead * Range(.62f, .95f) + side * (sign * Range(.62f, .95f)) + Vector3.Up * Range(-.34f, .12f)).Normalized();
                    float size = last ? Mathf.Clamp(.42f * reach, .34f, .86f) : (1.02f * (1 - s) + .46f) * Mathf.Clamp(reach / 1.7f, .42f, 1) * Range(.82f, 1.2f);
                    var normal = (Vector3.Up * .9f + dir * .55f + heading * .25f).Normalized();
                    Spray(at, heading * size, size * .98f, last ? Range(-.3f, .3f) : sign * Range(-.15f, .6f), Range(.16f, .46f), Range(.06f, .26f), normal, Spruce + l % 2, green, last || size > .8f ? 2 : 1);
                    // Short twigs hang from the underside and close the bough.
                    if (l % 2 == 0 && t < .75f)
                        Spray(at, (dir * Range(-.1f, .6f) + side * Range(-.5f, .5f) + Vector3.Down * .8f).Normalized() * size * .60f, size * .60f, Range(-1.5f, 1.5f), 0, .05f, normal, Spruce + (l / 2) % 2, green * .86f, 1);
                }
            }
        }
        // Short shoots crowd around the leader.
        for (int j = 0; j < 22; j++)
        {
            float t = j / 21f;
            var side = Direction(phase + j * 2.39996f);
            var way = (side * (1.05f - .95f * t) + Vector3.Up * (.45f + .9f * t)).Normalized();
            float size = Mathf.Lerp(.82f, .46f, t) * Range(.85f, 1.15f);
            Spray(Center(13.4f + 2.75f * t), way * size, size, Range(-.7f, .7f), .3f, .05f, (Vector3.Up + side).Normalized(), Spruce + j % 2, new Color(.076f, .122f, .050f));
        }
    }

    private void Alder()
    {
        float bias = .57f * _variant, split = 1.48f + (_variant - 3) * .77f;
        var lean = Direction(bias);
        var fork = Vector3.Up * split + lean * .176f;
        Bole(h => Vector3.Up * h + lean * (.176f * Mathf.Clamp(h / split, 0, 1.6f)),
            [-.55f, -.16f, -.03f, .04f, .10f, .17f, .26f, .37f, .52f, .72f, .72f + .33f * (split - .72f), .72f + .67f * (split - .72f), split, split + .16f, split + .26f], .176f, .150f, split);
        // Close the bole inside the limbs that grow from it.
        for (int k = _skin.Count - Sides - 1; k < _skin.Count; k++) _skin.Move(k, _skin.At(k).Lerp(fork + Vector3.Up * .3f, .85f));
        // Each fork reaches for a different opening in the canopy.
        int count = _variant == 4 ? 4 : 5;
        for (int j = 0; j < count; j++)
        {
            float angle = bias + Tau * j / (count - 1) + Range(-.43f, .43f);
            float top = j == 0 ? 10.4f : Range(6.5f, 9.6f), spread = j == 0 ? .53f : Range(1.9f, 3.1f);
            var axis = Direction(angle) * spread + Vector3.Up * (top - split);
            var elbow = Direction(angle + .67f) * Range(.10f, .85f);
            Vector3 Leader(float t) => fork + axis * t + elbow * Sin(PI * t) + lean * (.33f * t) + new Vector3(Sin(9 * t + j), 0, Sin(7 * t + 2 * j)) * (.10f * t);
            Span<Vector3> path = [fork - Vector3.Up * .34f - lean * .02f, fork + axis * .03f, Leader(.12f), Leader(.24f), Leader(.38f), Leader(.53f), Leader(.69f), Leader(.85f), Leader(1)];
            Stem(path, j == 0 ? .142f : .116f, .014f, 9);
            for (int i = 0; i < 11; i++)
            {
                float t = .20f + i * .075f + Range(-.034f, .034f);
                var root = Leader(t);
                float azimuth = j == 0 ? angle + i * 2.44f : angle + (i % 2 == 0 ? 1 : -1) * Range(.13f, 2.21f);
                var ray = Direction(azimuth);
                float size = Range(.72f, 1.14f) * (1.10f - .26f * t);
                var limb = ray * ((1.95f - 1.05f * t) * size) + Vector3.Up * Range(.42f, 1.42f);
                var middle = root + limb * .52f + Vector3.Down * Range(.10f, .32f);
                var end = root + limb;
                Stem([root, root.Lerp(middle, .55f), middle, end], .040f * (1.2f - .6f * t), .008f, 5);
                Clump(root, middle, end, ray, size, new Color(.108f * Range(.80f, 1.20f), .160f, .043f) * Range(.82f, 1.14f));
            }
        }
    }

    /// <summary>The leaves of one limb. They stand on the shell of a flattened
    /// ball around its end, so the sky shows between one limb and the next.</summary>
    private void Clump(Vector3 root, Vector3 middle, Vector3 end, Vector3 ray, float size, Color leaf)
    {
        const int sprays = 23;
        var heart = middle.Lerp(end, .55f);
        var girth = new Vector3(1.02f, .62f, 1.02f) * size;
        float turn = Range(0, Tau);
        for (int b = 0; b < sprays; b++)
        {
            float level = 1 - 1.62f * (b + .5f) / sprays;
            var outward = Direction(turn + b * 2.39996f) * Sqrt(1 - level * level) + Vector3.Up * level;
            var from = heart + outward * girth * Range(.22f, .72f);
            var heading = (outward * girth + ray * Range(.05f, .35f) + Vector3.Up * Range(-.22f, .30f)).Normalized();
            float length = Range(.48f, .92f) * size;
            if (b % 2 == 0) Stem([middle.Lerp(end, Range(.1f, .95f)), from.Lerp(heart, .3f) + Vector3.Down * .05f, from + heading * length * .3f], .011f, .003f, 3, .8f);
            var normal = (outward * .8f + (from - new Vector3(0, 5, 0)) * new Vector3(.16f, .07f, .16f) + Vector3.Up * .35f).Normalized();
            Spray(from, heading * length, length * .96f, Range(-1.0f, 1.0f), b % 3 == 0 ? 0 : Range(.10f, .42f), Range(.02f, .28f), normal, Broad + b % 2,
                leaf * Range(.88f, 1.12f), 1);
        }
    }

    /// <summary>A blade of grass as a solid folded strip.</summary>
    private void Grass(Vector3 root, Vector3 reach, float tall, float width, Color tint, int rows)
    {
        var side = Vector3.Up.Cross(reach).Normalized().Rotated(Vector3.Up, Range(-.8f, .8f));
        for (int j = 0; j <= rows; j++)
        {
            float t = (float)j / rows, half = width * (1 - .75f * t * t);
            var at = root + reach * (.25f * t + .75f * t * t) + Vector3.Up * (tall * (t - .20f * t * t * t));
            // The foot stands in the shade of the tuft and carries dust.
            var tone = (tint * (.62f + .50f * t)).Lerp(new Color(.120f, .092f, .056f), .55f * (1 - Mathf.SmoothStep(0, .25f, t)));
            var n = Vector3.Up * (.35f + reach.Length()) + reach * .6f;
            if (j == rows)
            {
                int tip = _skin.Point(at, n.Normalized(), new(.5f, 0), Blade, 1, tone);
                _skin.Triangle(tip - 2, tip, tip - 1);
                break;
            }
            _skin.Point(at - side * half, (n - side * .3f).Normalized(), new(0, 1 - t), Blade, t, tone);
            int id = _skin.Point(at + side * half, (n + side * .3f).Normalized(), new(1, 1 - t), Blade, t, tone);
            if (j > 0) _skin.Quad(id - 3, id - 2, id - 1, id);
        }
    }

    private void Tuft(int kind)
    {
        // Marram, sedge and cattail: a core of sprays inside a ring of real blades.
        var (cards, blades, tall, wide, bow, color) = kind switch
        {
            4 => (4, 27, 1.0f, .0064f, .62f, new Color(.190f, .170f, .076f)),
            5 => (4, 24, .92f, .0072f, .66f, new Color(.125f, .158f, .053f)),
            _ => (3, 16, 1.10f, .0135f, .40f, new Color(.104f, .150f, .038f))
        };
        for (int i = 0; i < cards; i++)
        {
            var dir = Direction(2.4f * i);
            Spray(dir * Range(.01f, .09f) - Vector3.Up * .05f, dir * Range(.06f, .24f) + Vector3.Up * Range(.82f, 1.15f), kind == 6 ? .74f : 1.05f,
                Range(-.3f, .3f), 0, 0, (Vector3.Up + dir * .6f).Normalized(), kind, color * Range(.86f, 1.16f));
        }
        for (int i = 0; i < blades; i++)
        {
            float t = (i + .5f) / blades;
            var dir = Direction(2.39996f * i + Range(-.4f, .4f));
            bool dead = Range(0, 1) < (kind == 4 ? .30f : .16f);
            var tint = dead ? new Color(.205f, .150f, .072f) * Range(.7f, 1.1f) : color * Range(.68f, 1.24f);
            float height = tall * Range(.45f, 1.05f) * (1.05f - .45f * t);
            Grass(dir * (.02f + .13f * Sqrt(t)) - Vector3.Up * .05f, dir * (bow * height * (.12f + t) * Range(.6f, 1.25f)), dead ? height * .55f : height, wide * Range(.6f, 1.25f), tint, i % 3 == 0 ? 3 : 2);
        }
    }

    /// <summary>Arching fronds around one crown, old ones low and new ones upright.</summary>
    private void Fronds()
    {
        for (int i = 0; i < 11; i++)
        {
            float age = i / 10f;
            var dir = Direction(2.39996f * i + Range(-.2f, .2f));
            float rise = Mathf.Lerp(1.25f, .34f, age) + Range(-.1f, .1f), length = Range(.72f, 1.0f) * (1.05f - .25f * Abs(age - .6f));
            var tint = new Color(.066f, .118f, .032f).Lerp(new Color(.112f, .120f, .036f), age * age * .6f) * Range(.82f, 1.18f);
            Spray(dir * .04f - Vector3.Up * .04f, (dir * Cos(rise) + Vector3.Up * Sin(rise)) * length, .52f * length, Range(-.35f, .35f), Range(-.35f, -.1f), .30f + .16f * age,
                (Vector3.Up + dir * .5f).Normalized(), Fern, tint, 3);
        }
    }

    // Head-high brush for the edge of a stand. Salal is a low dome of dark
    // leaves, and alder shoots stand up through it on thin stems.
    private void Thicket(bool alder)
    {
        int stems = alder ? 7 : 9, each = alder ? 6 : 5;
        var color = alder ? new Color(.104f, .152f, .044f) : new Color(.062f, .108f, .040f);
        for (int i = 0; i < stems; i++)
        {
            float t = (i + .5f) / stems;
            var dir = Direction(2.39996f * i + Range(-.3f, .3f));
            float height = alder ? Range(1.05f, 1.75f) * (1.05f - .3f * t) : Range(.42f, .66f) * (1.1f - .35f * t);
            float out_ = alder ? .10f + .45f * t : .12f + .55f * t;
            Vector3 At(float s) => dir * (.05f + .16f * t + out_ * s * s) + Vector3.Up * (height * s - .08f);
            Stem([At(0), At(.35f), At(.7f), At(1)], alder ? .013f : .008f, .003f, 3, .7f);
            for (int j = 0; j < each; j++)
            {
                float s = (alder ? .30f : .22f) + (.98f - .30f) * j / (each - 1);
                var heading = (Direction(2.39996f * (i + 5 * j) + Range(-.5f, .5f)) * Range(.6f, 1.1f) + dir * .35f + Vector3.Up * Range(.05f, .85f)).Normalized();
                if (j == each - 1) heading = (dir * .3f + Vector3.Up).Normalized();
                float size = Range(.44f, .70f) * (alder ? 1.12f - .3f * s : 1);
                Spray(At(s), heading * size, size, Range(-.8f, .8f), Range(.1f, .4f), Range(.02f, .22f), (heading + dir * .5f + Vector3.Up * .8f).Normalized(), Broad + (i + j) % 2, color * Range(.78f, 1.22f), 1);
            }
        }
    }

    internal static ArrayMesh Brush(bool alder)
    {
        var bush = new StandMeshes(alder ? 9 : 8);
        bush.Thicket(alder);
        return bush.Build(.30f);
    }

    // A trunk of this radius in metres. Whoever draws what is left of one scales it.
    private const float Thick = .2f;

    /// <summary>Torn wood across a trunk. Plates of fibre stand in rings on a rough floor, most of
    /// them short, and on one side a slab is left that gave way last.</summary>
    private void Tear()
    {
        const int sides = 15;
        int hub = _skin.Point(Vector3.Down * .01f, Vector3.Up, default, Wood, .1f, Colors.White);
        for (int k = 0; k <= sides; k++)
        {
            // The floor, and the wood under the bark that hides its edge.
            var out_ = Direction(Tau * k / sides);
            var rim = out_ * (.90f * Thick) + Vector3.Up * (k % sides % 2 == 0 ? -.05f : .02f);
            int id = _skin.Point(rim, (out_ + Vector3.Up * 2).Normalized(), new(k * .09f, .5f), Wood, .25f, Colors.White);
            _skin.Point(rim, out_, new(k * .09f, .5f), Wood, .55f, Colors.White);
            _skin.Point(out_ * (.88f * Thick) + Vector3.Down * .34f, out_, new(k * .09f, 0), Wood, .45f, Colors.White);
            if (k == 0) continue;
            _skin.Triangle(hub, id, id - 3);
            _skin.Quad(id - 2, id + 1, id - 1, id + 2);
        }
        ReadOnlySpan<int> plates = [4, 7, 11, 15];
        for (int ring = 0; ring < plates.Length; ring++)
            for (int i = 0; i < plates[ring]; i++)
            {
                float turn = Tau * (i + Range(-.3f, .3f)) / plates[ring] + ring, far = Thick * (.20f + .235f * ring), wide = Tau * far / plates[ring] * Range(.7f, 1.25f);
                float last = Pow(.5f + .5f * Cos(turn - 1.1f), 3), high = Range(.01f, .07f) + last * Range(.03f, .17f) + (i % 7 == 0 ? Range(.02f, .10f) : 0);
                var (out_, along) = (Direction(turn), Direction(turn + PI / 2));
                var foot = out_ * far + Vector3.Down * .06f;
                var top = foot + Vector3.Up * (high + .06f) + out_ * (high * Range(-.05f, .30f)) + along * (wide * Range(-.3f, .3f));
                Plate(foot, top, along * wide, along * (wide * Range(.4f, .9f)) + Vector3.Up * (Range(-.6f, .6f) * (high + .03f)), out_ * Range(.014f, .030f));
            }
    }

    // A plate of fibre that tears off aslant. Its faces have tones of their own, and it is darkest at its foot.
    private void Plate(Vector3 foot, Vector3 top, Vector3 side, Vector3 edge, Vector3 deep)
    {
        ReadOnlySpan<Vector3> low = [foot - side * .5f, foot + deep, foot + side * .5f, foot - deep], high = [top - edge * .5f, top + deep * .3f, top + edge * .5f, top - deep * .3f];
        for (int k = 0; k < 4; k++)
        {
            var (a, b, c, d) = (low[k], low[(k + 1) % 4], high[k], high[(k + 1) % 4]);
            var normal = (b - a).Cross(c - a).Normalized();
            if (normal.Dot(a + b - 2 * foot) < 0) normal = -normal;
            float tone = Range(.35f, 1), at = Range(0, 1), span = a.DistanceTo(b);
            int id = _skin.Point(a, normal, new(at, 0), Wood, tone * .45f, Colors.White);
            _skin.Point(b, normal, new(at + span, 0), Wood, tone * .45f, Colors.White);
            _skin.Point(c, normal, new(at + span * .3f, a.DistanceTo(c)), Wood, tone, Colors.White);
            _skin.Point(d, normal, new(at + span * .7f, b.DistanceTo(d)), Wood, tone, Colors.White);
            _skin.Quad(id, id + 1, id + 2, id + 3);
        }
    }

    /// <summary>The break at the end of a trunk, or with the roots a stump that stays.</summary>
    internal static ArrayMesh Break(bool roots)
    {
        var wood = new StandMeshes(roots ? 18 : 19);
        wood.Tear();
        if (roots)
        {
            // It broke this high above the ground.
            const float stub = .1f;
            wood._skin.Bole(h => Vector3.Up * (h - stub), _ => Thick, [-.55f, -.16f, -.03f, .03f, .07f, .11f, .14f], 6, .92f, Colors.White, PineBark, 2, default, new(.45f, .45f, .45f, .5f));
            // Bark tears off in tongues.
            for (int k = wood._skin.Count - 45; k < wood._skin.Count; k++)
                wood._skin.Move(k, wood._skin.At(k) + Vector3.Up * (.04f * Sin(k * 1.7f) + .03f * Sin(k * 3.3f)));
        }
        return wood._skin.Commit(new());
    }

    /// <summary>A long piece that was split off a trunk, one metre long, wide and deep. It is a few
    /// slats that hold together and end at different heights. One side still has its bark.</summary>
    internal static ArrayMesh Stave()
    {
        var wood = new StandMeshes(20);
        const int slats = 4;
        for (int i = 0; i < slats; i++)
        {
            float left = (float)i / slats - .5f, right = (i + 1f) / slats - .5f, middle = (left + right) / 2;
            float low = -.46f + (i == 1 ? 0 : i == 0 ? .05f : wood.Range(.06f, .26f)), high = .46f - (i == 2 ? 0 : i == 3 ? .07f : wood.Range(.08f, .30f));
            // As round as the trunk was outside, and deeper in the middle.
            float round = .22f - .9f * middle * middle, inside = -.18f - wood.Range(.05f, .30f) * (1 - 2 * Abs(middle));
            ReadOnlySpan<Vector3> section = [new(left, 0, .22f - .9f * left * left), new(right, 0, .22f - .9f * right * right), new(right, 0, inside), new(left, 0, inside * wood.Range(.8f, 1.1f))];
            ReadOnlySpan<float> rows = [low, low + wood.Range(.08f, .16f), high - wood.Range(.08f, .18f), high];
            float lean = wood.Range(-.03f, .03f), slant = wood.Range(-.55f, .55f);
            for (int side = 0; side < 4; side++)
            {
                var (a, b) = (section[side], section[(side + 1) % 4]);
                bool bark = side == 0;
                var normal = bark ? new Vector3(middle, 0, round).Normalized() : (b - a).Cross(Vector3.Up).Normalized();
                if (normal.Dot((a + b) / 2 - new Vector3(middle, 0, 0)) < 0) normal = -normal;
                float tone = wood.Range(.35f, 1), at = wood.Range(0, 1);
                for (int j = 0; j < rows.Length; j++)
                {
                    // Both ends run out into a thin edge.
                    float thin = j is 0 or 3 ? .12f : 1;
                    var heart = new Vector3(middle + lean * rows[j], rows[j], .04f * Cos(3 * rows[j]));
                    // It tears off aslant, one corner higher than the other.
                    Vector3 In(Vector3 p) => heart + new Vector3((p.X - middle) * (j is 0 or 3 ? .7f : 1), j is 0 or 3 ? slant * (p.X - middle) : 0, p.Z * thin);
                    int id = wood._skin.Point(In(a), normal, bark ? new(a.X * .12f + .5f, rows[j] * .5f) : new(at, rows[j]), bark ? PineBark : Wood, j is 0 or 3 ? tone : tone * .8f, Colors.White);
                    wood._skin.Point(In(b), normal, bark ? new(b.X * .12f + .5f, rows[j] * .5f) : new(at + .05f, rows[j]), bark ? PineBark : Wood, j is 0 or 3 ? tone : tone * .8f, Colors.White);
                    if (j > 0) wood._skin.Quad(id - 2, id - 1, id, id + 1);
                }
            }
        }
        return wood._skin.Commit(new());
    }

    /// <summary>A twig with its leaves that comes off a tree, half a metre long.</summary>
    internal static ArrayMesh Twig(bool pine)
    {
        var twig = new StandMeshes(pine ? 0 : 3);
        twig.Spray(Vector3.Back * -.25f, Vector3.Back * .5f, .46f, 0, .35f, .10f, Vector3.Up, pine ? Spruce : Broad, pine ? new(.074f, .116f, .047f) : new(.108f, .160f, .043f));
        return twig._skin.Commit(new());
    }

    internal static ArrayMesh Tree(int variant, bool light = false)
    {
        var stand = new StandMeshes(variant, light);
        if (stand._pine) stand.Conifer();
        else stand.Alder();
        return stand.Build(.10f);
    }

    internal static ArrayMesh Cover(int tile)
    {
        var grass = new StandMeshes(tile);
        if (tile == Fern) grass.Fronds();
        else grass.Tuft(tile);
        return grass.Build(.38f);
    }
}
