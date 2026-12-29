#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class LifeShapes : Outposts
{
    // Build shared landmark meshes once, before streaming starts. Reuse the
    // pole, tent and plant construction from the manned outposts.
    public GDict library = new GDict();
    public RandomNumberGenerator random = new RandomNumberGenerator();
    public StandardMaterial3D paint = new StandardMaterial3D();
    public ShaderMaterial rock = new ShaderMaterial();

    public GDict build()
    {
        random.Seed = 97312;
        paint.VertexColorUseAsAlbedo = true;
        paint.VertexColorIsSrgb = true;
        paint.Roughness = .81f;
        paint.CullMode = BaseMaterial3D.CullModeEnum.Disabled;
        rock.Shader = GD.Load<Shader>("res://shaders/mesa.gdshader");
        GroundMaterial.bind(rock);
        batch.Begin(Mesh.PrimitiveType.Triangles);
        lights.Begin(Mesh.PrimitiveType.Triangles);
        _arch();
        save("arch", rock);
        column(Vector3.Zero, 5.6, 19.0, .33);
        column(new Vector3(-1.0f, 0.0f, 2.0f), 4.2, 12.0, .85);
        save("spire", rock);
        column(Vector3.Zero, 1.3, 1.57, .8);
        column(new Vector3(1.5f, 0.0f, .3f), .8, .82, .5);
        save("stone", rock);
        _tent(Vector3.Zero, -1.0, DesertCamp.FLAME);
        save("tent");
        _tent(Vector3.Zero, 1.0, DesertCamp.OCEAN);
        save("shelter");
        _tower(Vector3.Zero, false);
        save("mast");
        glow.VertexColorUseAsAlbedo = true;
        glow.EmissionEnabled = true;
        glow.Emission = new Color("ff963d");
        glow.EmissionEnergyMultiplier = 5.0f;
        lights.GenerateNormals();
        lights.SetMaterial(glow);
        library["lamp"] = lights.Commit();
        foreach (string kind in new string[] { "palm", "tree", "bush" })
        {
            library[kind] = DesertPlants.plant(kind);
        }
        for (int i = 0; i < 3; i++)
        {
            balloon(i);
            save("balloon" + i.ToString());
        }
        brush();
        save("tumbleweed");
        TrailMeshes();
        return library;
    }

    public void save(string key) => save(key, null);
    public void save(string key, Material mat)
    {
        batch.GenerateNormals();
        batch.Index();
        batch.SetMaterial(mat != null ? mat : paint);
        library[key] = batch.Commit();
        batch.Clear();
        batch.Begin(Mesh.PrimitiveType.Triangles);
    }

    public void strip(Vector3[] previous, Vector3[] next, Color color) => strip(previous, next, color, false);
    public void strip(Vector3[] previous, Vector3[] next, Color color, bool smooth)
    {
        if (previous.Length == 0)
        {
            return;
        }
        for (int j = 0; j < previous.Length; j++)
        {
            int k = (j + 1) % previous.Length;
            if (smooth)
            {
                batch.SetSmoothGroup(0);
                batch.SetColor(color);
                foreach (Vector3 v in new Vector3[] { previous[j], previous[k], next[k], previous[j], next[k], next[j] })
                {
                    batch.AddVertex(v);
                }
            }
            else
            {
                _quad(previous[j], previous[k], next[k], next[j], color);
            }
        }
    }

    public void column(Vector3 at, double radius, double height, double tilt)
    {
        Vector3[] last = Array.Empty<Vector3>();
        int n = 23;
        double spin = random.Randf() * Math.Tau;
        double phase = random.Randf() * Math.Tau;
        GArray strata = new GArray
        {
            new GArray { -1.8, 1.19 },
            new GArray { 0.0, 1.25 },
            new GArray { .16, 1.01 },
            new GArray { .26, .97 },
            new GArray { .285, .89 },
            new GArray { .47, .78 },
            new GArray { .54, .76 },
            new GArray { .56, .89 },
            new GArray { .60, .91 },
            new GArray { .67, .76 },
            new GArray { .83, .7 },
            new GArray { .88, .66 },
            new GArray { .902, .86 },
            new GArray { .974, .85 },
            new GArray { 1.0, .71 },
            new GArray { 1.02, .01 }
        };
        foreach (Variant rowValue in strata)
        {
            GArray row = rowValue.AsGodotArray();
            double y = row[0].AsDouble() > 0 ? row[0].AsDouble() * height : row[0].AsDouble() * radius;
            Vector3[] layer = Array.Empty<Vector3>();
            for (int j = 0; j < n; j++)
            {
                double angle = Math.Tau * j / n;
                Vector3 d = new Vector3((float)Math.Cos(angle), 0.0f, (float)Math.Sin(angle));
                double factor = 1.0 + .11 * Math.Sin(angle * 5.0 + spin) + .16 * Math.Sin(angle * 3.0 + phase + y * .13) + .058 * Math.Sin(angle * 8.0 + spin);
                Vector3 q = at + d * (float)radius * (float)row[1].AsDouble() * (float)factor;
                q.X += (float)(tilt * y * .19);
                q.Y += (float)(y + radius * (.045 * Math.Sin(angle * 4.0 + phase) + .085 * d.X));
                Append(ref layer, q);
            }
            strip(last, layer, Colors.White.Darkened((float)(.12 + .09 * Math.Cos(y * 2.7))));
            last = layer;
        }
    }

    public void _arch()
    {
        foreach (double sign_x in new double[] { -1.0, 1.0 })
        {
            column(new Vector3((float)(sign_x * 14.0), 0.0f, 0.0f), 6.8, 19.3, -sign_x * .74);
            column(new Vector3((float)(sign_x * 18.0), 0.0f, 1.0f), 6.2, 12.2, -sign_x * .6);
            column(new Vector3((float)(sign_x * 22.0), 0.0f, -1.0f), 4.6, 7.5, sign_x * .56);
        }
        Vector3[] last = Array.Empty<Vector3>();
        for (int i = 0; i < 41; i++)
        {
            double a = Math.PI * i / 40.0;
            Vector3 crown = new Vector3((float)(Math.Cos(a) * 12.0), (float)(Math.Sin(a) * 12.0 + 5.0), (float)(Math.Sin(a * 4.0) * .6));
            Vector3[] ring = Array.Empty<Vector3>();
            for (int j = 0; j < 22; j++)
            {
                double b = Math.Tau * j / 22.0;
                double r = 3.12 + 1.38 * Math.Abs(Math.Cos(a)) + .36 * Math.Sin(b * 4.0 + a * 3.0) + .31 * Math.Cos(b * 7.0 - a * 4.0);
                Vector3 d = new Vector3((float)(Math.Cos(a) * Math.Cos(b)), (float)(Math.Sin(a) * Math.Cos(b)), (float)(Math.Sin(b) * 1.28));
                Append(ref ring, crown + d * (float)r + Vector3.Up * random.RandfRange(-.22f, .22f));
            }
            strip(last, ring, new Color("e3e3e3"));
            last = ring;
        }
    }

    public void balloon(int which)
    {
        GArray colors = new GArray
        {
            new GArray { DesertCamp.FLAME, new Color("922921"), Outposts.SUN, DesertCamp.DUCK },
            new GArray { DesertCamp.OCEAN, new Color("123b54"), DesertCamp.DUCK, Outposts.SUN },
            new GArray { new Color("a92a22"), new Color("f38d23"), DesertCamp.DUCK, new Color("30394a") }
        }[which].AsGodotArray();
        GArray profile = new GArray
        {
            new GArray { 0.0, 1.34 },
            new GArray { 1.0, 1.64 },
            new GArray { 3.0, 3.29 },
            new GArray { 5.0, 5.07 },
            new GArray { 7.0, 6.44 },
            new GArray { 9.0, 7.33 },
            new GArray { 11.0, 7.52 },
            new GArray { 13.0, 7.15 },
            new GArray { 15.0, 6.26 },
            new GArray { 16.7, 4.76 },
            new GArray { 17.8, 2.92 },
            new GArray { 18.23, .99 },
            new GArray { 18.32, .01 }
        };
        for (int i = 0; i < 20; i++)
        {
            double @base = Math.Tau * i / 20.0;
            Vector3[] last = Array.Empty<Vector3>();
            for (int j = 0; j < profile.Count; j++)
            {
                Vector3[] ring = Array.Empty<Vector3>();
                for (int k = 0; k < 5; k++)
                {
                    double a = @base + Math.Tau * .0125 * k;
                    double r = profile[j].AsGodotArray()[1].AsDouble() * (.965 + .05 * Math.Sin(k * Math.PI * .25));
                    Append(ref ring, new Vector3((float)(r * Math.Cos(a)), (float)profile[j].AsGodotArray()[0].AsDouble(), (float)(r * Math.Sin(a))));
                }
                if (last.Length != 0)
                {
                    int stripe = (i / 2) % 2;
                    if (new GArray { 4, 5, 8 }.Contains(j))
                    {
                        stripe = (i + j) % 4 < 2 ? 2 : 3;
                    }
                    if (new GArray { 1, 12 }.Contains(j))
                    {
                        stripe = 1;
                    }
                    for (int k = 0; k < 4; k++)
                    {
                        _quad(last[k], last[k + 1], ring[k + 1], ring[k], colors[stripe].AsColor());
                    }
                }
                last = ring;
            }
            if (i % 2 == 0)
            {
                Vector3 d = new Vector3((float)Math.Cos(@base), 0.0f, (float)Math.Sin(@base));
                _pole(d * 1.34f, d * .79f - Vector3.Up * 2.6f, .035, DesertCamp.IRON);
            }
            Vector3 q = new Vector3((float)Math.Cos(@base), 0.0f, (float)Math.Sin(@base));
            Vector3 w = new Vector3((float)Math.Cos(@base + Math.Tau / 20.0), 0.0f, (float)Math.Sin(@base + Math.Tau / 20.0));
            _quad(q * .81f - Vector3.Up * 2.55f, w * .81f - Vector3.Up * 2.55f, w * .73f - Vector3.Up * 3.9f, q * .73f - Vector3.Up * 3.9f, DesertCamp.ROPE);
        }
    }

    public void brush()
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
            _pole(d * .075f, @base, .012, color);
            foreach (double side in new double[] { -1.0, 1.0 })
            {
                Vector3 end = @base + bent.Rotated(Vector3.Right, (float)(side * .73)) * random.RandfRange(.14f, .22f);
                _pole(@base, end, .009, color);
                _pole(end, end + d.Rotated(Vector3.Up, (float)(side * 1.5)) * .102f, .006, color);
            }
        }
    }
}
