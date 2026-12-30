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
    // One rock for every landmark. The terrain binds its height maps to it, so
    // sand can bank against the feet.
    internal static readonly ShaderMaterial rock = new() { Shader = GD.Load<Shader>("res://shaders/mesa.gdshader") };

    public GDict build()
    {
        random.Seed = 97312;
        paint.VertexColorUseAsAlbedo = true;
        paint.VertexColorIsSrgb = true;
        paint.Roughness = .81f;
        paint.CullMode = BaseMaterial3D.CullModeEnum.Disabled;
        GroundMaterial.bind(rock);
        batch.Begin(Mesh.PrimitiveType.Triangles);
        lights.Begin(Mesh.PrimitiveType.Triangles);
        Landforms();
        foreach (string reach in new[] { "", "_far" })
        {
            library["tent" + reach] = CampModels.Get("tent" + reach, FLAME);
            library["shelter" + reach] = CampModels.Get("tent" + reach, OCEAN);
            library["mast" + reach] = CampModels.Get("mast" + reach, FLAME);
        }
        _lamp(Vector3.Up * 8);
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
