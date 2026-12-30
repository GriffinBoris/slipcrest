using Godot;

namespace Slipcrest.Runtime;

public partial class DesertFauna
{
    private static readonly Color Quill = new("232125"), Covert = new("2a282d"), Down = new("262428"), Bill = new("1f1c1b");
    private static readonly ShaderMaterial Plumage = new() { Shader = GD.Load<Shader>("res://shaders/feather.gdshader") };
    /// <summary>The shoulder on the body and the wrist along the arm.</summary>
    internal static readonly Vector3 Shoulder = new(.034f, .030f, .062f), Wrist = new(.285f, .012f, .030f);
    /// <summary>Height of the hip over the ground when a bird stands.</summary>
    internal const float Hip = .165f;

    /// <summary>One vaned feather. UV runs across the vane and along the shaft.</summary>
    private void Feather(Vector3 root, Vector3 tip, Vector3 across, float width, Color hue, float droop = 0, int rows = 5)
    {
        var up = (tip - root).Cross(across).Normalized();
        if (up.Y < 0) up = -up;
        var last = new Vector3[3];
        float from = 0;
        for (int j = 0; j <= rows; j++)
        {
            // Close rows near the tip keep it round.
            float v = 1 - Mathf.Pow(1 - (float)j / rows, 1.9f), end = Math.Max(0, (v - .84f) / .16f);
            float half = .5f * width * (.4f + .6f * Mathf.SmoothStep(0, .35f, v)) * Mathf.Sqrt(Math.Max(.004f, 1 - end * end));
            var at = root.Lerp(tip, v) - up * (droop * v * v);
            Vector3[] row = [at - across * half - up * half * .16f, at, at + across * half - up * half * .16f];
            if (j > 0)
                for (int k = 0; k < 2; k++)
                    foreach (var (r, s) in new[] { (0, k), (0, k + 1), (1, k + 1), (0, k), (1, k + 1), (1, k) })
                    {
                        batch.SetColor(hue);
                        batch.SetUV(new(s - 1, r == 0 ? from : v));
                        batch.AddVertex(r == 0 ? last[s] : row[s]);
                    }
            last = row;
            from = v;
        }
    }

    private void Raven()
    {
        // UV (0, -1) marks small body feathers.
        void Trunk(Slice[] cuts)
        {
            batch.SetUV(new(0, -1));
            Skin(cuts, 3, 14, .06f, Plain, (p, along, top) => along > .86f ? Bill : Down.Darkened(.2f * Mathf.SmoothStep(.2f, 1, -top)));
        }
        void Eyes(float y, float z)
        {
            batch.SetUV(new(0, -1));
            foreach (float side in new[] { -1f, 1f }) rounded(new(.029f * side, y, z), new(.0055f, .0065f, .0065f), new Color("080606"));
        }

        Trunk([new(0, -.200f, .010f, .008f), new(0, -.170f, .030f, .024f), new(-.004f, -.100f, .052f, .048f), new(-.008f, -.010f, .066f, .064f),
            new(-.004f, .080f, .059f, .060f), new(.006f, .145f, .044f, .047f), new(.014f, .185f, .039f, .041f), new(.018f, .222f, .034f, .036f),
            new(.015f, .250f, .021f, .024f), new(.011f, .268f, .012f, .018f), new(.007f, .300f, .008f, .013f), new(-.004f, .328f, .002f, .003f)]);
        Eyes(.026f, .228f);
        // The tail opens into a wedge.
        for (int i = 0; i < 9; i++)
        {
            float a = (i - 4) * .085f;
            var way = new Vector3(Mathf.Sin(a), 0, -Mathf.Cos(a));
            var root = new Vector3(.006f * (i - 4), .004f + .002f * Math.Abs(i - 4), -.13f);
            Feather(root, root + way * (.245f - .010f * Math.Abs(i - 4)), way.Cross(Vector3.Up), .050f, Quill);
        }
        save("bird", Plumage);

        // The arm carries the secondaries under two rows of coverts.
        void Spar(Vector3 from, Vector3 to, float thick, float thin)
        {
            Vector3[] low = [];
            batch.SetUV(new(0, -1));
            for (int j = 0; j <= 6; j++)
            {
                float f = j / 6f, r = Mathf.Lerp(thick, thin, f);
                var at = from.Lerp(to, f) + Vector3.Up * (.012f * Mathf.Sin(Mathf.Pi * f));
                var ring = new Vector3[8];
                for (int k = 0; k < 8; k++) ring[k] = at + new Vector3(0, r * .62f * Mathf.Sin(Mathf.Tau * k / 8), r * 1.5f * Mathf.Cos(Mathf.Tau * k / 8));
                strip(low, ring, Down, true);
                low = ring;
            }
        }
        Spar(new(-.02f, 0, .004f), Wrist, .018f, .012f);
        foreach (var (count, length, lift, width) in new[] { (10, .205f, 0f, .054f), (9, .115f, .007f, .050f), (9, .062f, .012f, .046f) })
            for (int i = 0; i < count; i++)
            {
                float f = (i + .3f) / count;
                var root = new Vector3(Wrist.X * f, .004f + lift + .012f * Mathf.Sin(Mathf.Pi * f) + .0007f * i, .008f + .020f * f);
                var way = new Vector3(-.10f + .30f * f, 0, -1).Normalized();
                Feather(root, root + way * length * (1 - .06f * f), way.Cross(Vector3.Up), width, lift > 0 ? Covert : Quill, lift > 0 ? .003f : .014f, lift > 0 ? 3 : 5);
            }
        save("wing", Plumage);

        // The hand spreads nine primaries. The outer ones stand apart.
        Spar(Vector3.Zero, new(.150f, .004f, -.010f), .012f, .005f);
        for (int i = 0; i < 9; i++)
        {
            float f = i / 8f, a = Mathf.Lerp(.06f, 1.36f, Mathf.Pow(f, .80f));
            var way = new Vector3(Mathf.Sin(a), .02f * f, -Mathf.Cos(a));
            var root = new Vector3(.016f + .128f * f, .003f + .0010f * i, -.008f * f);
            float length = i switch { 0 => .205f, 1 => .222f, 2 => .242f, 3 => .262f, 4 => .280f, 5 => .290f, 6 => .284f, 7 => .254f, _ => .200f };
            Feather(root, root + way * length, way.Cross(Vector3.Up).Normalized(), .050f - .017f * f, Quill, -.018f * f, 6);
            Feather(root + Vector3.Up * .006f, root + Vector3.Up * .006f + way * length * .40f, way.Cross(Vector3.Up).Normalized(), .040f - .014f * f, Covert, .003f, 3);
        }
        save("hand", Plumage);

        // At rest the back slopes, the head is level and the wings lie closed.
        Trunk([new(-.100f, -.173f, .010f, .008f), new(-.085f, -.147f, .030f, .024f), new(-.052f, -.087f, .052f, .048f), new(-.007f, -.009f, .066f, .066f),
            new(.036f, .058f, .058f, .061f), new(.080f, .096f, .046f, .049f), new(.114f, .120f, .040f, .042f), new(.137f, .150f, .036f, .038f),
            new(.143f, .182f, .028f, .031f), new(.141f, .204f, .013f, .019f), new(.137f, .236f, .009f, .014f), new(.124f, .266f, .002f, .003f)]);
        Eyes(.148f, .172f);
        Vector3 Lean(float x, float y, float z) => new Vector3(x, y, z).Rotated(Vector3.Right, -Mathf.Pi / 6);
        for (int i = 0; i < 5; i++)
            Feather(Lean(.004f * (i - 2), .006f, -.13f), Lean(.010f * (i - 2), .002f, -.328f + .008f * Math.Abs(i - 2)), Vector3.Right, .040f, Quill);
        foreach (float side in new[] { -1f, 1f })
        {
            // Primaries, secondaries and coverts, each row over the last.
            var edge = Lean(.42f * side, .91f, 0).Normalized();
            foreach (var (count, from, reach, high, low, puff, hue) in new[] { (4, .01f, .300f, .030f, -.012f, .000f, Quill), (6, .045f, .190f, .050f, -.022f, .004f, Quill),
                (6, .070f, .115f, .052f, -.026f, .008f, Covert), (5, .086f, .066f, .050f, -.022f, .011f, Covert) })
                for (int i = 0; i < count; i++)
                {
                    float f = (float)i / (count - 1), y = Mathf.Lerp(low, high, f);
                    float girth = Mathf.Sqrt(Math.Max(.1f, 1 - y * y / .0050f)) * .064f + puff + .002f;
                    var root = Lean(side * girth, y, from - .012f * f);
                    var tip = Lean(side * (.016f + .35f * girth * Math.Max(0, 1 - reach / .26f)), .55f * y + .006f + puff * .5f, from - reach - .03f * f);
                    Feather(root, tip, edge, .038f, hue, 0, 4);
                }
        }
        save("perch", Plumage);

        foreach (float side in new[] { -1f, 1f })
        {
            batch.SetUV(new(0, -1));
            rounded(new(.034f * side, .112f, -.010f), new(.019f, .040f, .025f), Down);
            var heel = new Vector3(.034f * side, .082f, -.020f);
            var foot = new Vector3(.036f * side, .008f, .002f);
            _pole(heel, foot, .0055, Bill);
            foreach (var (x, z) in new[] { (-.020f, .040f), (.004f, .050f), (.026f, .036f), (.002f, -.034f) })
                _pole(foot, foot + new Vector3(x * side, -.004f, z), .0042, Bill);
        }
        save("legs", Plumage);
    }
}
