#nullable disable
using Godot;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class DesertFauna : LifeShapes
{
    // +Z is the nose, Y up. Give the wing roots, neck and leg segments their
    // own mesh so each member of a flock or herd can move independently.
    public static readonly Color SOOT = new Color("302725");

    public void rounded(Vector3 center, Vector3 size, Color hue) => rounded(center, size, hue, 0.0);
    public void rounded(Vector3 center, Vector3 size, Color hue, double tilt)
    {
        Vector3[] last = Array.Empty<Vector3>();
        for (int j = 0; j < 9; j++)
        {
            Vector3[] ring = Array.Empty<Vector3>();
            double a = Math.PI * (j / 8.0 - .5);
            for (int k = 0; k < 14; k++)
            {
                double r = Math.Cos(a);
                Vector3 v = new Vector3((float)(r * Math.Cos(Math.Tau * k / 14.0)), (float)Math.Sin(a), (float)(r * Math.Sin(Math.Tau * k / 14.0)));
                Append(ref ring, center + (size * v).Rotated(Vector3.Right, (float)tilt));
            }
            strip(last, ring, hue.Darkened((float)((8.0 - j) * .027)), true);
            last = ring;
        }
    }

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

    public void animals()
    {
        Oryx();
        Raven();
    }
}
