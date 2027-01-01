using Godot;

namespace Slipcrest.Runtime;

/// <summary>Build the shared meshes once, before the first scenery cell appears.</summary>
internal sealed partial class DesertFauna
{
    private static readonly Color IRON = new("383c40");
    private static readonly Color ROPE = new("453b32");
    private static readonly Color DUCK = new("ede3c8");
    private static readonly Color FLAME = new("e64e21");
    private static readonly Color OCEAN = new("296476");
    private static readonly Color SUN = new("f2b239");
    private static readonly Color LAMP = new("ffbf6d");

    private readonly Dictionary<string, Mesh> library = [];
    private readonly RandomNumberGenerator random = new() { Seed = 97312 };
    private readonly SurfaceTool batch = new();
    private readonly StandardMaterial3D paint = new()
    {
        VertexColorUseAsAlbedo = true, VertexColorIsSrgb = true, Roughness = .81f,
        CullMode = BaseMaterial3D.CullModeEnum.Disabled
    };

    internal Dictionary<string, Mesh> Build()
    {
        batch.Begin(Mesh.PrimitiveType.Triangles);
        foreach (string reach in new[] { "", "_far" })
        {
            library["tent" + reach] = CampModels.Get("tent" + reach, FLAME);
            library["shelter" + reach] = CampModels.Get("tent" + reach, OCEAN);
            library["mast" + reach] = CampModels.Get("mast" + reach, FLAME);
        }
        // The red obstruction light at the top of the mast.
        Pole(Vector3.Up * 11, Vector3.Up * 11.42f, .149, LAMP);
        batch.GenerateNormals();
        batch.SetMaterial(new StandardMaterial3D
        {
            VertexColorUseAsAlbedo = true, EmissionEnabled = true, Emission = new Color("ff963d"),
            EmissionEnergyMultiplier = 5
        });
        library["lamp"] = batch.Commit();
        batch.Clear();
        batch.Begin(Mesh.PrimitiveType.Triangles);
        foreach (string kind in new[] { "palm", "tree", "bush" })
        {
            library[kind] = DesertPlants.plant(kind);
        }
        for (int i = 0; i < 3; i++)
        {
            Balloon(i);
            Save("balloon" + i.ToString());
        }
        Brush();
        Save("tumbleweed");
        var stone = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/boulder.gdshader") };
        GroundMaterial.Rock(stone);
        for (char kind = 'A'; kind <= 'C'; kind++)
        {
            Boulder();
            Save("block" + kind, stone);
        }
        Oryx();
        Raven();
        return library;
    }

    private void Save(string key, Material? mat = null)
    {
        batch.GenerateNormals();
        batch.Index();
        batch.SetMaterial(mat ?? paint);
        library[key] = batch.Commit();
        batch.Clear();
        batch.Begin(Mesh.PrimitiveType.Triangles);
    }

    private void Quad(Vector3 a, Vector3 b, Vector3 c, Vector3 d, Color color)
    {
        batch.SetColor(color);
        batch.SetSmoothGroup(uint.MaxValue);
        foreach (var p in new[] { a, b, c, a, c, d }) batch.AddVertex(p);
    }

    private void Pole(Vector3 a, Vector3 b, double r, Color color)
    {
        Vector3 up = (b - a).Normalized();
        Vector3 side = up.Cross(Math.Abs(up.Y) < .98 ? Vector3.Up : Vector3.Right).Normalized() * (float)r;
        Vector3 ahead = up.Cross(side);
        Vector3 last = side;
        for (int j = 1; j < 7; j++)
        {
            Vector3 v = side * (float)Math.Cos(Math.Tau * j / 6.0) + ahead * (float)Math.Sin(Math.Tau * j / 6.0);
            Quad(a + last, b + last, b + v, a + v, color);
            last = v;
        }
    }

    // A ball cut by flat joints, the way real blocks break.
    private void Boulder()
    {
        var joints = new Plane[15];
        for (int i = 0; i < joints.Length; i++)
        {
            float up = 1 - 2 * (i + .5f) / joints.Length, turn = 2.4f * i + random.RandfRange(-.4f, .4f), out_at = Mathf.Sqrt(1 - up * up);
            joints[i] = new(new Vector3(out_at * Mathf.Cos(turn), up, out_at * Mathf.Sin(turn)), random.RandfRange(.58f, .92f) * (1 - .26f * Mathf.Abs(up)));
        }
        const int side = 9;
        Vector3 Point(int face, int i, int j)
        {
            var on_cube = new Vector3(1, 2f * i / side - 1, 2f * j / side - 1) * (face % 2 == 0 ? 1 : -1);
            var ray = (face / 2 == 0 ? on_cube : face / 2 == 1 ? new(on_cube.Z, on_cube.X, on_cube.Y) : new(on_cube.Y, on_cube.Z, on_cube.X)).Normalized();
            float reach = 1.1f;
            foreach (var joint in joints)
                if (ray.Dot(joint.Normal) is > .05f and var facing) reach = Mathf.Min(reach, joint.D / facing);
            return ray * reach + Vector3.Up * .3f;
        }
        for (int face = 0; face < 6; face++)
            for (int i = 0; i < side; i++)
                for (int j = 0; j < side; j++)
                {
                    Vector3 a = Point(face, i, j), b = Point(face, i + 1, j), c = Point(face, i, j + 1), d = Point(face, i + 1, j + 1);
                    foreach (var p in face % 2 == 0 ? new[] { a, c, b, b, c, d } : [a, b, c, b, d, c]) batch.AddVertex(p);
                }
    }

    private void Strip(Vector3[] previous, Vector3[] next, Color color)
    {
        for (int j = 0; j < previous.Length; j++)
        {
            int k = (j + 1) % previous.Length;
            batch.SetSmoothGroup(0);
            batch.SetColor(color);
            foreach (var v in new[] { previous[j], previous[k], next[k], previous[j], next[k], next[j] })
                batch.AddVertex(v);
        }
    }

    private void Balloon(int which)
    {
        Color[] colors = which switch
        {
            0 => [FLAME, new("922921"), SUN, DUCK],
            1 => [OCEAN, new("123b54"), DUCK, SUN],
            _ => [new("a92a22"), new("f38d23"), DUCK, new("30394a")]
        };
        ReadOnlySpan<(float Height, double Radius)> profile =
        [
            (0, 1.34), (1, 1.64), (3, 3.29), (5, 5.07), (7, 6.44), (9, 7.33), (11, 7.52),
            (13, 7.15), (15, 6.26), (16.7f, 4.76), (17.8f, 2.92), (18.23f, .99), (18.32f, .01)
        ];
        var last = new Vector3[5];
        var ring = new Vector3[5];
        for (int i = 0; i < 20; i++)
        {
            double angle = Math.Tau * i / 20.0;
            for (int j = 0; j < profile.Length; j++)
            {
                for (int k = 0; k < 5; k++)
                {
                    double a = angle + Math.Tau * .0125 * k;
                    double r = profile[j].Radius * (.965 + .05 * Math.Sin(k * Math.PI * .25));
                    ring[k] = new((float)(r * Math.Cos(a)), profile[j].Height, (float)(r * Math.Sin(a)));
                }
                if (j > 0)
                {
                    int stripe = j switch
                    {
                        4 or 5 or 8 => (i + j) % 4 < 2 ? 2 : 3,
                        1 or 12 => 1,
                        _ => (i / 2) % 2
                    };
                    for (int k = 0; k < 4; k++)
                        Quad(last[k], last[k + 1], ring[k + 1], ring[k], colors[stripe]);
                }
                (last, ring) = (ring, last);
            }
            Vector3 q = new((float)Math.Cos(angle), 0, (float)Math.Sin(angle));
            Vector3 w = new((float)Math.Cos(angle + Math.Tau / 20.0), 0, (float)Math.Sin(angle + Math.Tau / 20.0));
            if (i % 2 == 0) Pole(q * 1.34f, q * .79f - Vector3.Up * 2.6f, .035, IRON);
            Quad(q * .81f - Vector3.Up * 2.55f, w * .81f - Vector3.Up * 2.55f, w * .73f - Vector3.Up * 3.9f, q * .73f - Vector3.Up * 3.9f, ROPE);
        }
    }

    private void Brush()
    {
        // A dry thistle with an open core and fine, forked tips.
        for (int i = 0; i < 42; i++)
        {
            double y = 2.0 * (i + .5) / 42.0 - 1.0;
            double r = Math.Sqrt(1.0 - y * y);
            Vector3 d = new Vector3((float)(Math.Cos(i * 2.4) * r), (float)y, (float)(Math.Sin(i * 2.4) * r));
            Vector3 bent = d.Rotated(Vector3.Up, .36f);
            Vector3 @base = d * .245f;
            Color color = new Color("7b5130").Lerp(new Color("e4b567"), random.Randf());
            Pole(d * .075f, @base, .012, color);
            foreach (double side in new double[] { -1.0, 1.0 })
            {
                Vector3 end = @base + bent.Rotated(Vector3.Right, (float)(side * .73)) * random.RandfRange(.14f, .22f);
                Pole(@base, end, .009, color);
                Pole(end, end + d.Rotated(Vector3.Up, (float)(side * 1.5)) * .102f, .006, color);
            }
        }
    }

    private void Rounded(Vector3 center, Vector3 size, Color hue)
    {
        Vector3[] last = [];
        for (int j = 0; j < 9; j++)
        {
            var ring = new Vector3[14];
            double a = Math.PI * (j / 8.0 - .5), r = Math.Cos(a);
            for (int k = 0; k < 14; k++)
            {
                double turn = Math.Tau * k / 14.0;
                ring[k] = center + size * new Vector3((float)(r * Math.Cos(turn)), (float)Math.Sin(a), (float)(r * Math.Sin(turn)));
            }
            Strip(last, ring, hue.Darkened((float)((8.0 - j) * .027)));
            last = ring;
        }
    }

    /// <summary>A cross section of a limb or trunk: its centre in the plane of
    /// symmetry, half width and half depth.</summary>
    private readonly record struct Slice(float Y, float Z, float Wide, float Deep);

    /// <summary>Skin a run of slices as one smooth surface. The outline follows
    /// a spline through the slices, and the colour is chosen at each vertex from
    /// its place along the run and the direction it faces.</summary>
    private void Skin(Slice[] cuts, int steps, int sides, float shift, Func<float, float, Color> hue)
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
                points[j, k] = p;
                colours[j, k] = hue(along, top);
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
}
