#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class WormShell : RefCounted
{
    // Shape the animal in local +Z. Each ring, the throat and the hinged
    // graspers get one immutable mesh shared by all views and riders.
    public static readonly Shader PAINT = GD.Load<Shader>("res://shaders/carapace.gdshader");
    public static GDict pieces = new GDict();
    public SurfaceTool surface = new SurfaceTool();
    public RandomNumberGenerator rng = new RandomNumberGenerator();

    public void begin()
    {
        rng.Seed = 41093;
        surface = new SurfaceTool();
        surface.Begin(Mesh.PrimitiveType.Triangles);
    }

    public void vertex(Vector3 v, Color pigment)
    {
        surface.SetColor(pigment);
        surface.AddVertex(v);
    }

    public void quad(Vector3 a, Vector3 b, Vector3 c, Vector3 d, Color low, Color high)
    {
        vertex(a, low);
        vertex(d, high);
        vertex(b, low);
        vertex(b, low);
        vertex(d, high);
        vertex(c, high);
    }

    public Vector3 radial(double a)
    {
        return new Vector3((float)Math.Cos(a), (float)Math.Sin(a), 0.0f);
    }

    public void lathe(GArray profile, int ribs, double depth) => lathe(profile, ribs, depth, 96);
    public void lathe(GArray profile, int ribs, double depth, int n)
    {
        Vector3[] previous = Array.Empty<Vector3>();
        Color @base = Colors.Black;
        foreach (Variant rowValue in profile)
        {
            GArray row = rowValue.AsGodotArray();
            Vector3[] band = Array.Empty<Vector3>();
            Color pigment = new Color(row[2].AsString()).SrgbToLinear();
            pigment.A = .25f;
            for (int j = 0; j < n; j++)
            {
                double a = Math.Tau * j / n;
                double lip = Math.Pow(.5 + .5 * Math.Cos(ribs * a), 1.7);
                double r = row[0].AsDouble() * (1.0 + depth * (lip - .5) + .012 * Math.Sin(a * 5.0 + row[1].AsDouble()));
                Append(ref band, radial(a) * (float)r + Vector3.Back * (float)(row[1].AsDouble() + .13 * lip));
            }
            if (previous.Length != 0)
            {
                for (int j = 0; j < n; j++)
                {
                    int k = (j + 1) % n;
                    float shade = rng.RandfRange(.89f, 1.08f);
                    quad(previous[j], previous[k], band[k], band[j], @base * shade, pigment * shade);
                }
            }
            previous = band;
            @base = pigment;
        }
    }

    public void spur(Vector3 root, Vector3 bow, Vector3 tip, double width, double flat, string dark, string light)
    {
        Vector3[] previous = Array.Empty<Vector3>();
        Color last = Colors.Black;
        Vector3 axis = (tip - root).Normalized();
        Vector3 edge = new Vector3(-root.Y, root.X, 0.0f).Normalized();
        if (Math.Abs(edge.Dot(axis)) > .9 || edge.IsZeroApprox())
        {
            edge = Vector3.Right;
        }
        Color low = new Color(dark).SrgbToLinear();
        Color high = new Color(light).SrgbToLinear();
        for (int layer = 0; layer < 6; layer++)
        {
            double t = layer * .2;
            Vector3 p = root.Lerp(bow, (float)t).Lerp(bow.Lerp(tip, (float)t), (float)t);
            Vector3 f = (bow - root).Lerp(tip - bow, (float)t).Normalized();
            Vector3 up = f.Cross(edge).Normalized();
            Vector3 side = up.Cross(f).Normalized();
            double r = width * (.02 + (1.0 - t) * (.88 + t * .55));
            Vector3[] band = Array.Empty<Vector3>();
            Color tint = low.Lerp(high, (float)Math.Sqrt(t));
            for (int j = 0; j < 8; j++)
            {
                double a = Math.Tau * j / 8.0;
                Append(ref band, p + (float)r * (side * (float)Math.Cos(a) + up * (float)flat * (float)Math.Sin(a)));
            }
            if (previous.Length != 0)
            {
                for (int j = 0; j < 8; j++)
                {
                    int k = (j + 1) % 8;
                    quad(previous[j], previous[k], band[k], band[j], last, tint);
                }
            }
            previous = band;
            last = tint;
        }
    }

    public void finish(string key)
    {
        surface.Index();
        surface.GenerateNormals();
        ArrayMesh mesh = surface.Commit();
        ShaderMaterial mat = new ShaderMaterial();
        mat.Shader = PAINT;
        mesh.SurfaceSetMaterial(0, mat);
        pieces[key] = mesh;
    }

    public void build()
    {
        if (pieces.Count != 0)
        {
            return;
        }
        begin();
        lathe(new GArray
        {
            new GArray { 3.51, -2.37, "392229" },
            new GArray { 3.89, -1.61, "452d2d" },
            new GArray { 4.08, -1.44, "b36640" },
            new GArray { 4.28, -1.35, "db9f61" },
            new GArray { 4.36, -1.21, "936443" },
            new GArray { 4.25, -.84, "664136" },
            new GArray { 4.20, -.43, "49312f" },
            new GArray { 4.15, .52, "7a503b" },
            new GArray { 3.98, .87, "bc7643" },
            new GArray { 3.71, .97, "402926" },
            new GArray { 3.62, 1.27, "241a1b" },
            new GArray { 3.75, 2.3, "6b4539" }
        }, 16, .056);
        for (int j = 0; j < 16; j++)
        {
            Vector3 d = radial(Math.Tau * j / 16.0);
            double h = Math.Max(0.0, d.Y);
            spur(d * 3.8f + Vector3.Back * .8f, d * (float)(4.8 + .54 * h) - Vector3.Back * .3f, d * (float)(4.43 + h * 1.1) - Vector3.Back * (float)(2.1 + h * .61), .86, .49, "452e2b", "c69762");
        }
        finish("plate");
        begin();
        lathe(new GArray
        {
            new GArray { 3.7, -3.6, "392028" },
            new GArray { 4.48, -2.5, "a4552b" },
            new GArray { 4.83, -1.8, "51332d" },
            new GArray { 4.78, -1.5, "32242a" },
            new GArray { 5.05, -1.33, "bd905c" },
            new GArray { 5.19, -.95, "80513b" },
            new GArray { 5.05, -.45, "6d3b2b" },
            new GArray { 4.80, .25, "b96c37" },
            new GArray { 4.5, .53, "ecd097" },
            new GArray { 4.25, .51, "70312c" },
            new GArray { 4.10, .33, "ab4931" },
            new GArray { 3.83, .07, "4c1822" },
            new GArray { 3.54, -.64, "ba5634" },
            new GArray { 3.4, -.85, "66252a" },
            new GArray { 3.09, -1.3, "9c3524" },
            new GArray { 2.77, -1.82, "501c27" },
            new GArray { 2.5, -2.23, "8a342b" },
            new GArray { 2.17, -2.9, "330e1b" },
            new GArray { 1.9, -3.2, "48181c" },
            new GArray { 1.0, -3.9, "140d16" },
            new GArray { 0.0, -4.6, "09070c" }
        }, 12, .048);
        for (int row = 0; row < 4; row++)
        {
            int count = 44 - row * 6;
            for (int j = 0; j < count; j++)
            {
                Vector3 d = radial(Math.Tau * (j + row * .45 + rng.RandfRange(-.13f, .13f)) / count);
                double z = .08 - row * .82;
                Vector3 foot = d * (float)(4.25 - row * .59) + Vector3.Back * (float)z;
                double reach = rng.RandfRange(.8f, 1.25f) * (1.23 - row * .14);
                spur(foot, foot + (Vector3.Back * .86f - d * .2f) * (float)reach, foot + (Vector3.Back * .73f - d) * (float)reach, .275 - row * .023, .84, "a45735", "fff1c1");
            }
        }
        finish("crown");
        begin();
        // Six mobile outer hooks with shorter barbs on the inside.
        spur(Vector3.Zero, new Vector3(2.0f, 0.0f, 2.1f), new Vector3(-.54f, 0.0f, 4.26f), 1.6, .54, "432328", "d59453");
        foreach (int j in new int[] { -1, 1 })
        {
            spur(new Vector3(.23f, (float)(j * .62), .18f), new Vector3(.84f, (float)(j * 1.34), 1.54f), new Vector3(-.72f, (float)(j * .9), 2.96f), .46, .72, "783824", "fde3a7");
        }
        spur(new Vector3(.86f, 0.0f, 1.65f), new Vector3(.71f, 0.0f, 3.83f), new Vector3(-1.42f, 0.0f, 4.68f), .86, .75, "7b492c", "ffdda0");
        finish("hook");
    }
}
