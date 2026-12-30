using Godot;

namespace Slipcrest.Runtime;

public partial class DesertFauna
{
    // Coat colours under a full desert sun. A pure white hide loses its form.
    private static readonly Color Coat = new("cdbda2"), Cream = new("a98a66"), Mask = new("2c211c"),
        Stocking = new("4a3023"), Horn = new("241e1b"), Hoof = new("1b1715");

    private static readonly ShaderMaterial Coating = new() { Shader = GD.Load<Shader>("res://shaders/hide.gdshader") };

    /// <summary>A cross section of a limb or trunk: its centre in the plane of
    /// symmetry, half width and half depth.</summary>
    private readonly record struct Slice(float Y, float Z, float Wide, float Deep);

    private static float Bump(float x, float centre, float reach)
    {
        float d = (x - centre) / reach;
        return Mathf.Exp(-d * d);
    }

    /// <summary>Skin a run of slices as one smooth surface. The outline follows
    /// a spline through the slices, and the colour is chosen at each vertex from
    /// its place along the run and the direction it faces.</summary>
    private void Skin(Slice[] cuts, int steps, int sides, float shift, Func<Vector3, float, float, Vector3> flesh, Func<Vector3, float, float, Color> hue)
    {
        int rows = (cuts.Length - 1) * steps;
        var points = new Vector3[rows + 1, sides];
        var colours = new Color[rows + 1, sides];
        Slice At(float f)
        {
            int i = Math.Clamp((int)f, 0, cuts.Length - 2);
            float t = f - i;
            Slice a = cuts[Math.Max(0, i - 1)], b = cuts[i], c = cuts[i + 1], d = cuts[Math.Min(cuts.Length - 1, i + 2)];
            float Blend(float p, float q, float r, float s) => Mathf.CubicInterpolate(q, r, p, s, t);
            return new Slice(Blend(a.Y, b.Y, c.Y, d.Y), Blend(a.Z, b.Z, c.Z, d.Z),
                Math.Max(.002f, Blend(a.Wide, b.Wide, c.Wide, d.Wide)), Math.Max(.002f, Blend(a.Deep, b.Deep, c.Deep, d.Deep)));
        }
        for (int j = 0; j <= rows; j++)
        {
            float f = (float)j / steps, along = (float)j / rows;
            Slice cut = At(f), before = At(Math.Max(0, f - .1f)), after = At(Math.Min(cuts.Length - 1, f + .1f));
            var run = new Vector3(0, after.Y - before.Y, after.Z - before.Z).Normalized();
            var up = run.Cross(Vector3.Right);
            for (int k = 0; k < sides; k++)
            {
                float a = Mathf.Tau * k / sides;
                float top = -Mathf.Sin(a);
                // Narrow along the back and full below.
                float wide = cut.Wide * Mathf.Cos(a) * (1 - shift * top);
                var p = new Vector3(wide, cut.Y, cut.Z) + up * (top * cut.Deep);
                p = flesh(p, along, top);
                points[j, k] = p;
                colours[j, k] = hue(p, along, top);
            }
        }
        batch.SetSmoothGroup(0);
        for (int j = 0; j < rows; j++)
            for (int k = 0; k < sides; k++)
            {
                int n = (k + 1) % sides;
                foreach (var (r, s) in new[] { (j, k), (j, n), (j + 1, n), (j, k), (j + 1, n), (j + 1, k) })
                {
                    batch.SetColor(colours[r, s]);
                    batch.AddVertex(points[r, s]);
                }
            }
    }

    private static Vector3 Plain(Vector3 p, float along, float top) => p;

    private void Oryx()
    {
        // Rump, tucked flank, deep barrel, withers and the root of the neck.
        Skin(
        [
            new(.050f, -.655f, .012f, .025f), new(.045f, -.635f, .080f, .120f), new(.040f, -.57f, .132f, .196f), new(.036f, -.45f, .164f, .238f),
            new(.050f, -.29f, .150f, .208f), new(.022f, -.10f, .176f, .238f), new(-.012f, .11f, .184f, .276f), new(-.004f, .29f, .160f, .296f),
            new(.040f, .43f, .124f, .254f), new(.085f, .54f, .094f, .194f), new(.120f, .61f, .062f, .126f), new(.130f, .635f, .010f, .020f)
        ], 3, 22, .16f, (p, along, top) =>
        {
            // Haunch, shoulder and the hollow between them.
            float side = Math.Abs(p.X) < .001f ? 0 : Math.Sign(p.X);
            float low = 1 - Math.Abs(top);
            float swell = .040f * Bump(p.Z, -.44f, .13f) * Bump(p.Y, -.04f, .17f) + .038f * Bump(p.Z, .32f, .10f) * Bump(p.Y, -.06f, .18f)
                - .020f * Bump(p.Z, -.22f, .09f) * Bump(p.Y, .02f, .15f) - .012f * Bump(p.Z, .16f, .05f) * Bump(p.Y, .02f, .16f);
            p.X += side * low * swell;
            // Withers stand up behind the neck and hip bones show over the rump.
            if (top > 0) p.Y += top * top * (.022f * Bump(p.Z, .25f, .10f) + .013f * Bump(p.Z, -.43f, .09f));
            return p;
        }, (p, along, top) =>
        {
            var c = Coat.Lerp(Cream, .55f * Mathf.SmoothStep(.12f, .30f, p.Y + .04f * Mathf.Sin(p.Z * 31)));
            // A chestnut band divides the flank from the shaded belly.
            float band = Bump(p.Y, -.175f + .03f * Mathf.Sin(p.Z * 5), .045f) * Mathf.SmoothStep(-.52f, -.30f, p.Z) * (1 - Mathf.SmoothStep(.24f, .40f, p.Z));
            c = c.Lerp(new Color("6b4329"), .62f * band);
            return c.Darkened(.34f * Mathf.SmoothStep(.35f, 1, -top));
        });
        // The tail hangs from the croup and ends in a dark brush.
        Skin([new(.150f, -.615f, .024f, .030f), new(.075f, -.690f, .017f, .019f), new(-.06f, -.725f, .012f, .013f), new(-.17f, -.735f, .013f, .014f),
            new(-.26f, -.745f, .032f, .036f), new(-.36f, -.750f, .026f, .030f), new(-.45f, -.755f, .003f, .003f)], 2, 8, 0, Plain,
            (p, along, top) => along < .5f ? Coat.Darkened(.12f) : Mask);
        save("oryx", Coating);
        Neck();
        Limbs();
    }

    private void Neck()
    {
        // The hinge is at the origin, buried in the chest.
        Skin(
        [
            new(-.10f, -.08f, .085f, .150f), new(.02f, -.01f, .108f, .190f), new(.13f, .065f, .092f, .160f), new(.24f, .135f, .074f, .126f),
            new(.35f, .190f, .062f, .102f), new(.44f, .228f, .056f, .088f), new(.50f, .245f, .030f, .040f)
        ], 3, 16, .10f, Plain, (p, along, top) =>
        {
            // A short upright mane along the crest and a dark fold at the throat.
            var c = Coat.Lerp(Cream, .75f * Mathf.SmoothStep(.55f, 1, top));
            return c.Lerp(Mask, .55f * Mathf.SmoothStep(.86f, 1, -top) * Mathf.SmoothStep(.3f, .7f, along)).Darkened(.18f * Mathf.SmoothStep(.2f, 1, -top));
        });
        // Skull, brow, cheek and a long muzzle.
        Skin(
        [
            new(.478f, .175f, .012f, .014f), new(.480f, .195f, .046f, .056f), new(.462f, .245f, .063f, .080f), new(.430f, .305f, .066f, .086f),
            new(.394f, .365f, .055f, .073f), new(.356f, .425f, .042f, .056f), new(.322f, .480f, .036f, .046f), new(.299f, .517f, .037f, .041f),
            new(.284f, .540f, .024f, .026f), new(.280f, .546f, .003f, .004f)
        ], 3, 18, .10f, Plain, (p, along, top) =>
        {
            // A dark blaze down the nose, a stripe through each eye to the jaw
            // and a pale muzzle, as on every oryx.
            float blaze = Mathf.SmoothStep(.60f, .82f, top) * Mathf.SmoothStep(.22f, .32f, along) * (1 - Mathf.SmoothStep(.70f, .80f, along));
            float eye = Bump(along + .16f * top, .40f, .055f) * (1 - Mathf.SmoothStep(.55f, .75f, Math.Abs(top)));
            float nose = Mathf.SmoothStep(.90f, .95f, along);
            var c = Coat.Lerp(Cream, .25f * Mathf.SmoothStep(.4f, 1, -top));
            return c.Lerp(Mask, Math.Clamp(blaze + eye + nose, 0, .94f));
        });
        foreach (float side in new[] { -1f, 1f })
        {
            rounded(new Vector3(.060f * side, .446f, .312f), new Vector3(.012f, .017f, .018f), new Color("0d0a09"));
            // Ears are cupped leaves held out behind the horns.
            var root = new Vector3(.046f * side, .505f, .185f);
            var tip = root + new Vector3(.120f * side, .066f, -.040f);
            var last = Array.Empty<Vector3>();
            for (int j = 0; j <= 6; j++)
            {
                float f = j / 6f, wide = .034f * Mathf.Pow(Math.Max(0, Mathf.Sin(Mathf.Pi * (.12f + .88f * f))), .8f) + .001f;
                var at = root.Lerp(tip, f) + Vector3.Up * (.018f * Mathf.Sin(Mathf.Pi * f));
                var ring = new[] { at + Vector3.Back * wide, at + new Vector3(0, .010f, .2f * wide), at + Vector3.Forward * wide, at + new Vector3(0, -.012f, 0) };
                strip(last, ring, j > 4 ? Mask : Coat.Darkened(.08f), true);
                last = ring;
            }
            // Long, nearly straight horns, ringed over the lower half.
            Vector3[] low = Array.Empty<Vector3>();
            for (int j = 0; j <= 30; j++)
            {
                float f = j / 30f;
                var at = new Vector3(side * (.026f + .055f * f), .520f + .660f * f, .205f - .235f * f - .080f * f * f);
                float ridge = f < .62f ? 1 + .13f * (j % 2) : 1;
                float r = .0175f * Mathf.Pow(1 - f, .72f) * ridge + .0012f;
                var ring = new Vector3[8];
                for (int k = 0; k < 8; k++)
                    ring[k] = at + new Vector3(r * Mathf.Cos(Mathf.Tau * k / 8), 0, r * Mathf.Sin(Mathf.Tau * k / 8));
                strip(low, ring, Horn, true);
                low = ring;
            }
        }
        save("neck", Coating);
    }

    private void Limbs()
    {
        // Joint to joint along Y at unit length. The width stays in metres.
        void Limb(Slice[] cuts, Func<float, Color> hue)
        {
            const int Sides = 12, Steps = 4;
            batch.SetSmoothGroup(0);
            (Vector3, Color) Corner(int row, int k)
            {
                int i = Math.Min(row / Steps, cuts.Length - 2);
                float t = (float)(row - i * Steps) / Steps;
                Slice a = cuts[Math.Max(0, i - 1)], b = cuts[i], c = cuts[i + 1], d = cuts[Math.Min(cuts.Length - 1, i + 2)];
                float Blend(float p, float q, float r, float s) => Mathf.CubicInterpolate(q, r, p, s, t);
                float y = Mathf.Lerp(b.Y, c.Y, t), angle = Mathf.Tau * k / Sides;
                float wide = Math.Max(.001f, Blend(a.Wide, b.Wide, c.Wide, d.Wide)), deep = Math.Max(.001f, Blend(a.Deep, b.Deep, c.Deep, d.Deep));
                return (new Vector3(wide * Mathf.Cos(angle), y, Blend(a.Z, b.Z, c.Z, d.Z) + deep * Mathf.Sin(angle)), hue(y));
            }
            for (int row = 0; row < (cuts.Length - 1) * Steps; row++)
                for (int k = 0; k < Sides; k++)
                    foreach (var (r, s) in new[] { (row, k), (row, k + 1), (row + 1, k + 1), (row, k), (row + 1, k + 1), (row + 1, k) })
                    {
                        var (at, colour) = Corner(r, s % Sides);
                        batch.SetColor(colour);
                        batch.AddVertex(at);
                    }
        }
        Limb([new(-.42f, 0, .012f, .030f), new(-.22f, 0, .040f, .092f), new(.02f, 0, .055f, .108f), new(.24f, 0, .054f, .092f), new(.48f, .004f, .040f, .060f), new(.76f, .004f, .029f, .040f), new(.94f, 0, .031f, .037f), new(1.03f, 0, .028f, .032f)],
            y => Coat.Darkened(.03f).Lerp(Stocking, Mathf.SmoothStep(.44f, .80f, y)));
        save("upper", Coating);
        Limb([new(-.04f, 0, .028f, .032f), new(.05f, .002f, .030f, .036f), new(.18f, 0, .020f, .025f), new(.60f, 0, .0165f, .0205f), new(.78f, 0, .021f, .026f), new(.86f, .004f, .019f, .024f), new(.93f, .012f, .025f, .034f)],
            y => Stocking.Lerp(Coat.Darkened(.08f), Mathf.SmoothStep(.58f, .72f, y)));
        Limb([new(.915f, .012f, .027f, .037f), new(1.0f, .024f, .033f, .050f), new(1.035f, .026f, .032f, .050f), new(1.036f, .026f, .001f, .001f)], y => Hoof);
        save("shin", Coating);
    }
}
