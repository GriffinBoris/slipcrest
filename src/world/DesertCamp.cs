#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class DesertCamp : Node3D
{
    public static readonly Color IRON = new Color("383c40");
    public static readonly Color ROPE = new Color("453b32");
    public static readonly Color DUCK = new Color("ede3c8");
    public static readonly Color FLAME = new Color("e64e21");
    public static readonly Color OCEAN = new Color("296476");
    public static readonly Color SUN = new Color("f2b239");
    public static readonly Color LAMP = new Color("ffbf6d");
    public SurfaceTool batch = new SurfaceTool();
    public SurfaceTool lights = new SurfaceTool();
    public StandardMaterial3D glow = new StandardMaterial3D();
    public Godot.Collections.Array<OmniLight3D> poles = [];

    public void atmosphere(int index)
    {
        glow.EmissionEnergyMultiplier = (float)(index == 2 ? 6.4 : 2.1);
        CampModels.Dusk(index is 1 or 2 ? 1 : 0);
        foreach (var light in poles)
        {
            light.Visible = index == 2 || index == 1;
            light.LightEnergy = 6.5f;
        }
    }

    public void sunlight(double gold, double night)
    {
        double factor = Mathf.SmoothStep(.54, 1.0, gold);
        glow.EmissionEnergyMultiplier = (float)Mathf.Lerp(2.1, 6.4, night);
        CampModels.Dusk((float)factor);
        foreach (var light in poles)
        {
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

    public void block(Vector3 c, Vector3 size, Color tint)
    {
        Vector3 r = Vector3.Right * size.X * .5f, v = Vector3.Up * size.Y * .5f, u = Vector3.Back * size.Z * .5f;
        // Turn each pair of faces about an axis, so that all six wind outward.
        for (int n = 0; n < 2; n++)
        {
            _quad(c + r + v + u, c + r + v - u, c + r - v - u, c + r - v + u, tint);
            _quad(c + r + v + u, c - r + v + u, c - r + v - u, c + r + v - u, tint);
            _quad(c + r + v + u, c + r - v + u, c - r - v + u, c - r + v + u, tint);
            (r, v, u) = (-v, -r, -u);
        }
    }

    // The red obstruction light above a mast. Its lens glows, so it is drawn
    // with the other lamps.
    public void _lamp(Vector3 tip) => _pole(tip + Vector3.Up * 3.0f, tip + Vector3.Up * 3.42f, .149, LAMP);

    protected void Stand(string name, Vector3 at, double turn, Color accent)
    {
        AddChild(new MeshInstance3D
        {
            Mesh = CampModels.Get(name, accent),
            Position = at,
            Rotation = new Vector3(0, (float)turn, 0),
            VisibilityRangeEnd = 580.0f
        });
    }

}
