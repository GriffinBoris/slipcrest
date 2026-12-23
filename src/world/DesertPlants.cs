#nullable disable
using Godot;
using GDict = Godot.Collections.Dictionary;

namespace Slipcrest.Runtime;

public partial class DesertPlants : RefCounted
{
    // Shared, seeded meshes. Bark and foliage batch independently, so only
    // the leaves need a two-sided alpha test in the shadow pass.
    public const double HEIGHT = 7.6;
    public static GDict meshes = new GDict();
    public RandomNumberGenerator rng = new RandomNumberGenerator();
    public SurfaceTool wood = new SurfaceTool();
    public SurfaceTool leaves = new SurfaceTool();

    public static ArrayMesh plant(string kind)
    {
        if (!meshes.ContainsKey(kind))
        {
            DesertPlants builder = new DesertPlants();
            meshes[kind] = builder.build(kind);
        }
        return meshes[kind].As<ArrayMesh>();
    }

    public ArrayMesh build(string kind)
    {
        rng.Seed = (ulong)(kind == "tree" ? 87534 : 8103);
        wood.Begin(Mesh.PrimitiveType.Triangles);
        leaves.Begin(Mesh.PrimitiveType.Triangles);
        if (kind == "tree")
        {
            acacia();
        }
        else if (kind == "bush")
        {
            shrub();
        }
        else if (kind == "palm")
        {
            palm();
        }
        ShaderMaterial bark = new ShaderMaterial();
        bark.Shader = GD.Load<Shader>("res://shaders/bark.gdshader");
        bark.SetShaderParameter("grain", GD.Load<Texture2D>("res://assets/sand/grain.jpg"));
        wood.SetMaterial(bark);
        wood.Index();
        ArrayMesh mesh = wood.Commit();
        ShaderMaterial foliage = new ShaderMaterial();
        foliage.Shader = GD.Load<Shader>("res://shaders/foliage.gdshader");
        foliage.SetShaderParameter("sprays", GD.Load<Texture2D>("res://assets/ground/foliage.png"));
        leaves.SetMaterial(foliage);
        leaves.Index();
        return leaves.Commit(mesh);
    }

    public void limb(Vector3 a, Vector3 b, double r0, double r1, Color hue) => limb(a, b, r0, r1, hue, 7);
    public void limb(Vector3 a, Vector3 b, double r0, double r1, Color hue, int sides)
    {
        Vector3 axis = a.DirectionTo(b);
        Vector3 radial = axis.Cross(Math.Abs(axis.Z) < .9 ? Vector3.Back : Vector3.Right).Normalized();
        float length = a.DistanceTo(b);
        double turn = rng.Randf() * Math.Tau;
        for (int j = 0; j < sides; j++)
        {
            foreach (int key in new int[] { 0, 2, 1, 2, 3, 1 })
            {
                double t = key >> 1;
                double u = j + (key & 1) / sides;
                Vector3 ray = radial.Rotated(axis, (float)(u * Math.Tau));
                double warp = Math.Sin(5.0 * u * Math.Tau + turn);
                double r = Mathf.Lerp(r0, r1, t) * (1.0 + .073 * warp);
                wood.SetNormal((ray + axis * (float)((r0 - r1) / length)).Normalized());
                wood.SetColor(hue.SrgbToLinear() * (float)(.9 + .1 * warp));
                wood.SetUV(new Vector2((float)u, (float)(t * length)));
                wood.AddVertex(a.Lerp(b, (float)t) + ray * (float)r);
            }
        }
    }

    public void ribbon(int tile, Color color, Vector3 from, Vector3 to, Vector3 left, Vector3 right, double t0, double t1)
    {
        Vector2 offset = new Vector2(tile % 2, tile / 2);
        Vector3 normal = (left + right).Cross(to - from).Normalized();
        if (normal.Y < 0.0)
        {
            normal = -normal;
        }
        normal = (normal + Vector3.Up * .62f).Normalized();
        Color hue = color.SrgbToLinear();
        foreach (int key in new int[] { 0, 1, 2, 2, 1, 3 })
        {
            double s = key & 1;
            bool start = key < 2;
            double t = start ? t0 : t1;
            Vector3 across = start ? left : right;
            Vector3 point = start ? from : to;
            Color tint = hue * (float)(.53 + .60 * t);
            tint.A = (float)(t * t);
            leaves.SetColor(tint);
            leaves.SetNormal(normal);
            leaves.SetUV((offset + new Vector2((float)s, (float)(1.0 - t))) * .5f);
            leaves.AddVertex(point + across * (float)(2.0 * s - 1.0));
        }
    }

    public void spray(Vector3 at, Vector3 ray, double width, Color hue, int tile)
    {
        Vector3 side = ray.Cross(Vector3.Up).Normalized().Rotated(ray.Normalized(), rng.RandfRange(-.89f, .89f)) * (float)width;
        Vector3 mid = at + ray * .48f + Vector3.Up * (float)width * .28f;
        Vector3 tip = at + ray;
        ribbon(tile, hue, at, mid, side, side, 0.0, .5);
        ribbon(tile, hue, mid, tip, side, side.Rotated(ray.Normalized(), .24f), .5, 1.0);
    }

    // Overlap short, tapering sections to give old wood a crooked silhouette.
    public void bough(Vector3 a, Vector3 b, double r0, double r1, Color hue, int sides)
    {
        Vector3 axis = a.DirectionTo(b);
        Vector3 side = axis.Cross(Vector3.Back).Normalized();
        float turn = rng.RandfRange((float)(-Math.PI), (float)Math.PI);
        Vector3 bow = side.Rotated(axis, turn) * a.DistanceTo(b) * rng.RandfRange(.065f, .16f);
        Vector3 start = a - axis * (float)r0 * .61f;
        Vector3 last = start;
        int rows = 5;
        for (int i = 0; i < rows; i++)
        {
            double u = (i + 1.0) / rows;
            double t = u * u * (3.0 - 2.0 * u);
            Vector3 at = start.Lerp(b, (float)u) + bow * (float)Math.Sin(Math.PI * u) + side * .031f * (float)Math.Sin(3.0 * Math.PI * u);
            double size = Mathf.Lerp(r0, r1, t);
            double v = i / rows;
            double @base = Mathf.Lerp(r0, r1, v * v * (3.0 - 2.0 * v));
            limb(last - axis * (float)@base * .39f, at + axis * (float)size * .36f, @base, size, hue, sides);
            last = at;
        }
    }

    public void acacia()
    {
        Color trunk = new Color("775742");
        Vector3 joint = new Vector3(.21f, 1.04f, .04f);
        Vector3 fork = new Vector3(.47f, 1.83f, .31f);
        bough(Vector3.Down * .86f, joint, .41, .244, trunk, 16);
        bough(joint, fork, .251, .20, trunk, 13);
        for (int i = 0; i < 7; i++)
        {
            Vector3 @out = Vector3.Right.Rotated(Vector3.Up, (float)(i * 2.4));
            limb(joint * .42f, @out * rng.RandfRange(.62f, 1.06f) - Vector3.Up * .21f, .111, .028, trunk, 8);
        }
        for (int i = 0; i < 10; i++)
        {
            Vector3 ray = Vector3.Right.Rotated(Vector3.Up, (float)(i * 2.39996));
            Vector3 start = joint.Lerp(fork, (float)(i > 5 ? 1.0 : rng.RandfRange(.02f, .91f)));
            Vector3 shoulder = start + ray * rng.RandfRange(.44f, 1.24f) + Vector3.Up * rng.RandfRange(.39f, 1.1f);
            Vector3 @out = ray.Rotated(Vector3.Up, rng.RandfRange(-.54f, .54f));
            Vector3 end = shoulder + @out * rng.RandfRange(.37f, 1.46f) + Vector3.Up * rng.RandfRange(.46f, 1.14f);
            bough(start, shoulder, .127, .080, trunk, 9);
            bough(shoulder, end, .087, .052, trunk, 7);
            for (int j = 0; j < 5; j++)
            {
                Vector3 branch = @out.Rotated(Vector3.Up, (float)(j * 1.21 + rng.RandfRange(-.33f, .33f)));
                Vector3 axis = j % 2 != 0 ? end : shoulder;
                Vector3 mid = axis + branch * rng.RandfRange(.36f, 1.18f) + Vector3.Up * rng.RandfRange(.31f, .81f);
                Vector3 tip = mid + branch.Rotated(Vector3.Up, -.61f) * .49f + Vector3.Up * .36f;
                limb(axis, mid, .049, .025, trunk);
                limb(mid, tip, .032, .012, trunk, 5);
                Color hue = new Color("657233").Lerp(new Color("a5a457"), rng.Randf());
                for (int k = 0; k < 6; k++)
                {
                    Vector3 twig = Vector3.Right.Rotated(Vector3.Up, (float)(k * 2.4 + i));
                    float rise = rng.RandfRange(-.38f, .88f);
                    Vector3 leaf = twig * rng.RandfRange(.55f, 1.37f) + Vector3.Up * rise;
                    spray(mid.Lerp(tip, rng.Randf()), leaf, rng.RandfRange(.32f, .69f), hue.Lightened((float)(rise * .09)), k % 2);
                }
            }
        }
    }

    public void shrub()
    {
        for (int i = 0; i < 18; i++)
        {
            Vector3 ray = Vector3.Right.Rotated(Vector3.Up, (float)(i * 2.4));
            Vector3 end = ray * rng.RandfRange(.1f, .76f) + Vector3.Up * rng.RandfRange(.25f, .95f);
            Vector3 root = ray * rng.RandfRange(.0f, .13f) - Vector3.Up * .18f;
            limb(root, end, .024, .009, new Color("715337"), 5);
            Color hue = new Color("7e854c").Lerp(new Color("c8b074"), rng.Randf());
            for (int j = 0; j < 5; j++)
            {
                Vector3 leaf = ray.Rotated(Vector3.Up, (float)(j * 1.25)) * rng.RandfRange(.25f, .6f) + Vector3.Up * rng.RandfRange(.16f, .53f);
                spray(root.Lerp(end, rng.RandfRange(.38f, .95f)), leaf, .29, hue, 2);
            }
        }
    }

    public void palm()
    {
        Vector3 bend = new Vector3(.69f, 0.0f, -.38f);
        Vector3 tip = Vector3.Down;
        for (int i = 0; i < 43; i++)
        {
            double t = (i + 1.0) / 43.0;
            Vector3 next = bend * (float)t * (float)t + Vector3.Up * (float)(t * HEIGHT);
            double r = .162 + .085 * Math.Pow(1.0 - t, 4.0) + .052 * Mathf.SmoothStep(.81, 1.0, t);
            limb(tip - Vector3.Up * .016f, next, r * 1.23, r, new Color("99704d").Darkened((float)(rng.Randf() * .26)), 13);
            tip = next;
        }
        for (int i = 0; i < 34; i++)
        {
            double crown = i / 33.0;
            Vector3 ray = Vector3.Right.Rotated(Vector3.Up, (float)(i * 2.39996));
            Vector3 side = ray.Cross(Vector3.Up);
            double reach = rng.RandfRange(2.6f, 3.66f) * (1.0 - .57 * Math.Pow(crown, 4.0));
            Color hue = new Color("56672d").Lerp(new Color("a0a54d"), rng.Randf());
            if (i < 7)
            {
                hue = new Color("be8b50").Darkened((float)(rng.Randf() * .36));
                reach *= .51;
            }
            Vector3 @base = tip - Vector3.Up * (float)(.54 * (1.0 - crown));
            Vector3 previous = @base;
            float twist = rng.RandfRange(-.48f, .48f);
            Vector3 half = side * .78f;
            for (int j = 0; j < 10; j++)
            {
                double t = (j + 1.0) * .1;
                Vector3 pos = @base + ray * (float)reach * (float)t + side * twist * (float)t * (float)t;
                pos += Vector3.Up * (float)t * (float)(.51 + 3.72 * crown - 2.63 * t);
                Vector3 across = side.Rotated(ray, (float)(twist * t)) * .78f;
                ribbon(3, hue, previous, pos, half, across, j * .1, t);
                if (j < 5)
                {
                    limb(previous, pos, .041 - .005 * j, .036 - .005 * j, new Color("98743f"), 5);
                }
                previous = pos;
                half = across;
            }
        }
    }
}
