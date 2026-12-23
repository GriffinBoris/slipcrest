#nullable disable
using Godot;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

public partial class DesertCamp : Node3D
{
    public static readonly Color IRON = new Color("383c40");
    public static readonly Color ROPE = new Color("453b32");
    public static readonly Color DUCK = new Color("ede3c8");
    public static readonly Color FLAME = new Color("e64e21");
    public static readonly Color OCEAN = new Color("296476");
    public static readonly Color LAMP = new Color("ffbf6d");
    public const double HEIGHT = 4.4;
    public SurfaceTool batch = new SurfaceTool();
    public SurfaceTool lights = new SurfaceTool();
    public StandardMaterial3D glow = new StandardMaterial3D();
    public GArray poles = new GArray();

    public override void _Ready()
    {
        Vector2 p = Parks.SITES[4].AsVector2() + new Vector2(0.0f, 11.0f);
        Position = new Vector3(p.X, 43.0f, p.Y);
        batch.Begin(Mesh.PrimitiveType.Triangles);
        lights.Begin(Mesh.PrimitiveType.Triangles);
        foreach (double side in new double[] { -1.0, 1.0 })
        {
            for (int j = 0; j < 3; j++)
            {
                Vector3 center = new Vector3((float)(18.0 * side), (float)HEIGHT, (float)(21.0 + 15.0 * j + 1.6 * side));
                _tent(center, side, (j == 1) == (side > 0.0) ? FLAME : OCEAN);
            }
            _tower(new Vector3((float)(18.0 * side), (float)HEIGHT, (float)(side < 0 ? 13.0 : 59.0)), side < 0.0);
        }
        foreach (double z in new double[] { 16.0, 38.0, 56.0 })
        {
            _festoon(z);
        }
        StandardMaterial3D cloth = new StandardMaterial3D();
        cloth.VertexColorUseAsAlbedo = true;
        cloth.VertexColorIsSrgb = true;
        cloth.CullMode = BaseMaterial3D.CullModeEnum.Disabled;
        cloth.Roughness = .79f;
        glow.AlbedoColor = LAMP;
        glow.EmissionEnabled = true;
        glow.Emission = LAMP;
        glow.CullMode = BaseMaterial3D.CullModeEnum.Disabled;
        _finish(batch, cloth);
        _finish(lights, glow);
        batch.Begin(Mesh.PrimitiveType.Triangles);
        lights.Begin(Mesh.PrimitiveType.Triangles);
        _kites();
        _finish(batch, cloth);
        _finish(lights, glow);
        batch.Clear();
        lights.Clear();
        atmosphere(0);
    }

    public void atmosphere(int index)
    {
        glow.EmissionEnergyMultiplier = (float)(index == 2 ? 6.4 : 2.1);
        foreach (Variant lightValue in poles)
        {
            OmniLight3D light = lightValue.As<OmniLight3D>();
            light.Visible = index == 2 || index == 1;
            light.LightEnergy = 6.5f;
        }
    }

    public void sunlight(double gold, double night)
    {
        double factor = Mathf.SmoothStep(.54, 1.0, gold);
        glow.EmissionEnergyMultiplier = (float)Mathf.Lerp(2.1, 6.4, night);
        foreach (Variant lightValue in poles)
        {
            OmniLight3D light = lightValue.As<OmniLight3D>();
            light.Visible = factor > .01;
            light.LightEnergy = (float)(6.5 * factor);
        }
    }

    public void _finish(SurfaceTool st, Material mat)
    {
        st.SetMaterial(mat);
        st.GenerateNormals();
        st.Index();
        MeshInstance3D node = new MeshInstance3D();
        node.Mesh = st.Commit();
        node.VisibilityRangeEnd = 580.0f;
        AddChild(node);
    }

    public void _quad(Vector3 a, Vector3 b, Vector3 c, Vector3 d, Color color)
    {
        SurfaceTool st = color == LAMP ? lights : batch;
        st.SetColor(color);
        st.SetSmoothGroup(uint.MaxValue);
        foreach (Vector3 p in new Vector3[] { a, b, c, a, c, d })
        {
            st.AddVertex(p);
        }
    }

    public void _pole(Vector3 a, Vector3 b, double r) => _pole(a, b, r, IRON);
    public void _pole(Vector3 a, Vector3 b, double r, Color color)
    {
        Vector3 up = (b - a).Normalized();
        Vector3 side = up.Cross(Math.Abs(up.Y) < .98 ? Vector3.Up : Vector3.Right).Normalized() * (float)r;
        Vector3 ahead = up.Cross(side);
        Vector3 last = side;
        for (int j = 1; j < 7; j++)
        {
            Vector3 v = side * (float)Math.Cos(Math.Tau * j / 6.0) + ahead * (float)Math.Sin(Math.Tau * j / 6.0);
            _quad(a + last, b + last, b + v, a + v, color);
            last = v;
        }
    }

    public void _tent(Vector3 p, double sign_x, Color accent)
    {
        // The ridge frame is open to the lane. Four strips of striped waxed
        // canvas dip between the battens and turn down into a narrow valance.
        Vector3 x = Vector3.Right * (float)sign_x;
        Vector3 z = Vector3.Back;
        foreach (double i in new double[] { -1.0, 1.0 })
        {
            foreach (double j in new double[] { -1.0, 1.0 })
            {
                Vector3 post = p + x * (float)(i * 3.0) + z * (float)(j * 4.0);
                _pole(post - Vector3.Up * .45f, post + Vector3.Up * 2.43f, .065);
                _pole(post + Vector3.Up * 2.34f, p + z * (float)(4.0 * j) + Vector3.Up * 4.24f, .061);
                if (i < 0)
                {
                    Vector3 panel = post + Vector3.Up * 2.21f;
                    _quad(panel, panel - z * (float)(2.63 * j), panel - z * (float)(2.24 * j) * .51f - Vector3.Up * 2.22f, post, accent);
                }
            }
        }
        Vector3 a = p + 3.0f * x - 4.0f * z;
        _quad(a, a + 8.0f * z, a + 8.0f * z + Vector3.Up * 2.42f, a + Vector3.Up * 2.42f, DUCK);
        for (int j = 0; j < 10; j++)
        {
            Color color = new GArray { 0, 2, 7, 9 }.Contains(j) ? accent : DUCK;
            Vector3 start = p + z * (float)(-4.37 + .874 * j);
            foreach (double sign_d in new double[] { -1.0, 1.0 })
            {
                Vector3 last = start + Vector3.Up * 4.24f;
                for (int strip = 1; strip < 6; strip++)
                {
                    double t = strip / 5.0;
                    double h = 4.24 - 1.93 * t - .24 * Math.Sin(t * Math.PI);
                    Vector3 v = start + x * (float)sign_d * (float)(3.42 * t) + Vector3.Up * (float)h;
                    _quad(last, v, v + z * .874f, last + z * .874f, color);
                    last = v;
                }
                _quad(last, last + z * .874f, last + z * .874f - Vector3.Up * .32f, last - Vector3.Up * .32f, color);
            }
        }
        _pole(p - 4.0f * z + Vector3.Up * 4.22f, p + 4.0f * z + Vector3.Up * 4.22f, .082);
    }

    public void _tower(Vector3 p, bool tall)
    {
        int extent = tall ? 13 : 8;
        for (int level = 0; level < extent; level++)
        {
            Vector3 q = p + Vector3.Up * level;
            double r = 1.25 - .078 * level;
            for (int side = 0; side < 3; side++)
            {
                Vector3 dir = Vector3.Right.Rotated(Vector3.Up, (float)(Math.Tau * side / 3.0));
                Vector3 a = q + dir * (float)r;
                Vector3 b = q + dir.Rotated(Vector3.Up, (float)(Math.Tau / 3.0)) * (float)r;
                Vector3 top = q + Vector3.Up + dir * (float)(r - .078);
                _pole(a, top, .075, level % 4 < 2 ? FLAME : DUCK);
                _pole(a, b, .044);
                _pole(b, top, .031);
            }
        }
        Vector3 tip = p + Vector3.Up * extent;
        _pole(tip - Vector3.Up, tip + Vector3.Up * 3.0f, .104);
        _pole(tip + Vector3.Up * 3.0f, tip + Vector3.Up * 3.42f, .149, LAMP);
        _pole(tip - Vector3.Right * 1.3f, tip + Vector3.Right * 1.3f, .083);
        foreach (double side in new double[] { -1.0, 1.0 })
        {
            Vector3 q = tip + Vector3.Right * (float)side * 1.2f;
            _pole(q, q + Vector3.Up * 1.45f, .052, DUCK);
        }
    }

    public void _festoon(double z)
    {
        foreach (double side in new double[] { -1.0, 1.0 })
        {
            Vector3 foot = new Vector3((float)(side * 14.55), (float)(HEIGHT - .65), (float)z);
            Vector3 head = foot + Vector3.Up * 6.0f;
            _pole(foot, head, .105);
            _pole(head, head + Vector3.Up * .35f, .16, LAMP);
            OmniLight3D light = new OmniLight3D();
            light.Position = foot + Vector3.Up * 4.1f - Vector3.Right * (float)side * 2.0f;
            light.LightColor = LAMP;
            light.LightEnergy = 6.5f;
            light.OmniRange = 20.0f;
            light.OmniAttenuation = 1.14f;
            light.DistanceFadeEnabled = true;
            light.DistanceFadeBegin = 132.0f;
            poles.Add(light);
            AddChild(light);
        }
        Vector3 previous = new Vector3(-14.55f, (float)(HEIGHT + 5.2), (float)z);
        for (int i = 1; i < 41; i++)
        {
            double t = i / 40.0;
            Vector3 at = new Vector3((float)(29.1 * (t - .5)), (float)(HEIGHT + 5.2 - 2.62 * Math.Sin(Math.PI * t)), (float)z);
            _pole(previous, at, .026, ROPE);
            if (i % 2 == 0)
            {
                _pole(at, at - Vector3.Up * .32f, .108, LAMP);
            }
            else
            {
                Vector3 point = (at + previous) * .5f + new Vector3(.11f, -.69f, .24f);
                _quad(previous, at, point, point, i % 4 == 1 ? FLAME : DUCK);
            }
            previous = at;
        }
    }

    // Flexible pennants in pairs mark the brinks from the flat approach.
    public void _kites()
    {
        foreach (double rise in new double[] { 38.0, 85.0, 143.0, 209.0, 287.0 })
        {
            foreach (double side in new double[] { -1.0, 1.0 })
            {
                Vector2 at = Parks.SITES[2].AsVector2() + new Vector2((float)(10.7 * side), (float)(rise - 2.0));
                Vector3 @base = new Vector3(at.X, (float)Sand.park_floor(at.X, at.Y), at.Y) - Position;
                Vector3 top = @base + Vector3.Up * 5.0f;
                _pole(@base - Vector3.Up * .45f, top, .047);
                _pole(top, top + Vector3.Up * .24f, .086, LAMP);
                Vector3 previous = @base + Vector3.Up * 2.0f;
                for (int i = 0; i < 12; i++)
                {
                    double t = (i + 1) / 12.0;
                    Vector3 end = @base + Vector3.Up * (float)(2.0 + 3.0 * t);
                    Vector3 spread = new Vector3((float)(side * .94), -.23f, .26f) * (float)(.69 + .31 * Math.Sin(t * Math.PI));
                    Color color = new GArray { 1, 4, 10 }.Contains(i) ? DUCK : FLAME;
                    _quad(previous, end, end + spread, previous + spread, color);
                    previous = end;
                }
            }
        }
    }
}
