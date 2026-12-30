#nullable disable
using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class Outposts : DesertCamp
{
    public static readonly Color RUST = new Color("96492a");
    public static readonly Color ZINC = new Color("b6b7aa");
    public static readonly Color SUN = new Color("f2b239");
    public StandardMaterial3D panels = new StandardMaterial3D();
    public ShaderMaterial siding = new ShaderMaterial();
    private readonly List<Node3D> fixtures = [];
    internal readonly List<Node3D> rotors = [];
    private bool seated;
    public static readonly Color GLASS = new Color("264955");
    public static readonly Color CEMENT = new Color("978d7a");
    private readonly List<Node3D> crates = [];

    internal enum Kind { Mill, Tower, Rail, Wreck }
    internal readonly record struct Fixture(Kind Kind, Vector2 At, float Yaw, string Sign = null)
    {
        internal Transform3D Pose(Sand sand)
        {
            float y = (float)sand.@base(At.X, At.Y);
            var turn = new Basis(Vector3.Up, Yaw);
            if (Kind is Kind.Wreck or Kind.Rail)
            {
                var up = new Vector3((float)(sand.@base(At.X - 2, At.Y) - sand.@base(At.X + 2, At.Y)),
                    4, (float)(sand.@base(At.X, At.Y - 2) - sand.@base(At.X, At.Y + 2)));
                turn = new Basis(new Quaternion(Vector3.Up, up.Normalized())) * turn;
            }
            if (Kind == Kind.Wreck)
            {
                y -= .57f;
                turn *= new Basis(Vector3.Back, .21f);
            }
            return new(turn, new(At.X, y, At.Y));
        }

        internal Vector4[] Contacts(Sand sand)
        {
            var pose = Pose(sand);
            Vector4 Ball(float x, float y, float z, float r)
            {
                var p = pose * new Vector3(x, y, z);
                return new(p.X, p.Y, p.Z, r);
            }
            if (Kind == Kind.Wreck)
                return [Ball(0, 1, -1.4f, 1), Ball(0, 1.2f, 0, 1.17f), Ball(0, 1, 1.4f, 1)];
            if (Kind == Kind.Rail)
            {
                var rail = new Vector4[13];
                for (int i = 0; i < rail.Length; i++) rail[i] = Ball(-3 + .5f * i, .79f, 0, .43f);
                return rail;
            }
            bool pump = Kind == Kind.Mill;
            var shaft = new Vector4[pump ? 11 : 14];
            for (int i = 0; i < shaft.Length; i++)
                shaft[i] = Ball(0, i + .5f, 0, pump ? 2 - .13f * i : 1.2f - .052f * i);
            return shaft;
        }
    }

    // The pump at the start also drives the delivery trough. Pairs of rails
    // and radio towers mark road junctions, river crossings and the salt run.
    internal static readonly Fixture[] Stops =
    [
        new(Kind.Mill, new(23, 47), -.44f),
        new(Kind.Rail, new(-248, -244), Mathf.Pi / 2, "COPPER WELLS"),
        new(Kind.Mill, new(-264, -218), -.53f),
        new(Kind.Wreck, new(380, 402), .6f),
        new(Kind.Rail, new(-495, 406), Mathf.Pi / 2, "SIX PACK"),
        new(Kind.Tower, new(-988, 1002), -.4f),
        new(Kind.Rail, new(-977, 1003), 0, "HIGH DIVIDE"),
        new(Kind.Rail, new(70, 1170), Mathf.Pi, "STAR PASS"),
        new(Kind.Mill, new(90, 1184), -.4f),
        new(Kind.Tower, new(1118, 905), -.3f),
        new(Kind.Mill, new(592, 185), -.37f),
        new(Kind.Mill, new(461, -446), -.5f),
        new(Kind.Wreck, new(452, -868), -.45f),
        new(Kind.Rail, new(Wash.X + 81, Wash.Z - 88), Mathf.Pi, "HERON WASH"),
        new(Kind.Mill, new(Wash.X + 91, Wash.Z - 81), -.48f),
        new(Kind.Tower, new(1281, -1181), .7f),
        new(Kind.Rail, new(1295, -1161), Mathf.Pi, "MIRAGE FLATS"),
        new(Kind.Rail, new(1293, -376), Mathf.Pi, "1/2 MI"),
        new(Kind.Wreck, new(1513, -1073), -.52f),
        new(Kind.Mill, new(326, -1609), -.4f),
        new(Kind.Tower, new(240, -2299), .8f),
        new(Kind.Rail, new(227, -2296), Mathf.Pi, "ALDER FLATS"),
        new(Kind.Tower, new(-118, -2495), -.55f)
    ];

    public override void _Ready()
    {
        panels.VertexColorUseAsAlbedo = true;
        panels.VertexColorIsSrgb = true;
        panels.CullMode = BaseMaterial3D.CullModeEnum.Disabled;
        panels.Roughness = .73f;
        siding.Shader = GD.Load<Shader>("res://shaders/siding.gdshader");
        siding.SetShaderParameter("grain", GD.Load<Texture2D>("res://assets/sand/grain.jpg"));
        district();
        foreach (var stop in Stops)
        {
            if (stop.Kind == Kind.Mill)
                _mill(stop.At, rotors.Count * .79);
            else if (stop.Kind == Kind.Rail)
            {
                batch.Begin(Mesh.PrimitiveType.Triangles);
                for (int i = -1; i <= 1; i++)
                    block(new(2.9f * i, .25f, 0), new(.21f, 2.6f, .21f), IRON);
                block(new(0, 1.18f, 0), new(6, .65f, .26f), OCEAN);
                block(new(0, .57f, 0), new(6, .19f, .26f), ZINC);
                var board = _place(stop.At);
                signs(board, stop.Sign, 1.18, .0065, 0);
                board.GetChild<Node3D>(-1).Position += Vector3.Back * .14f;
            }
            else
            {
                var mesh = stop.Kind == Kind.Tower ? CampModels.Get("tall_mast", FLAME) :
                    VehicleRig.catalog(VehicleRig.HEAVY)["Truck"].AsGodotArray()[0].As<Mesh>();
                var item = new MeshInstance3D { Mesh = mesh, VisibilityRangeEnd = stop.Kind == Kind.Tower ? 580 : 155 };
                if (stop.Kind == Kind.Wreck)
                    item.MaterialOverride = new StandardMaterial3D { AlbedoColor = RUST.Darkened(.23f), Roughness = .98f };
                AddChild(item);
                fixtures.Add(item);
            }
        }
    }

    private MeshInstance3D _place(Vector2 at)
    {
        _finish(batch, panels);
        Node3D obj = (Node3D)GetChild(-1);
        obj.Position = new Vector3(at.X, 0.0f, at.Y);
        fixtures.Add(obj);
        batch.Clear();
        return (MeshInstance3D)obj;
    }

    private void _mill(Vector2 at, double phase)
    {
        var tower = new MeshInstance3D
        {
            Mesh = CampModels.Get("mill", FLAME),
            Position = new Vector3(at.X, 0, at.Y),
            VisibilityRangeEnd = 580
        };
        var wheel = new MeshInstance3D
        {
            Mesh = CampModels.Get("mill_rotor", FLAME),
            Position = new Vector3(0, 11.15f, -1),
            Rotation = new Vector3(0, 0, (float)phase),
            VisibilityRangeEnd = 580
        };
        tower.AddChild(wheel);
        AddChild(tower);
        fixtures.Add(tower);
        rotors.Add(wheel);
    }

    public void _beacon(Vector2 at, int index, Color color)
    {
        batch.Begin(Mesh.PrimitiveType.Triangles);
        _pole(Vector3.Down * 1.2f, Vector3.Up * 5.4f, .074, DesertCamp.ROPE);
        for (int j = 0; j < 3; j++)
        {
            Vector3 stem = Vector3.Up * (float)(5.36 - j * .72);
            Vector3 reach = new Vector3((float)(1.53 - j * .19), -.24f, .48f);
            _quad(stem, stem + reach, stem + reach - Vector3.Up * .04f, stem - Vector3.Up * .59f, j == 1 ? DesertCamp.DUCK : color);
        }
        for (int j = 0; j < index + 1; j++)
        {
            Vector3 a = Vector3.Up * (float)(1.32 + j * .26);
            _pole(a, a + Vector3.Up * .12f, .082, SUN);
        }
        _place(at);
    }

    public void sync(Sand world)
    {
        if (seated) return;
        seated = true;
        int districtCount = fixtures.Count - Stops.Length;
        for (int i = 0; i < districtCount; i++)
        {
            var p = fixtures[i].Position;
            fixtures[i].Position = p with { Y = (float)world.@base(p.X, p.Z) };
        }
        for (int i = 0; i < Stops.Length; i++) fixtures[districtCount + i].Transform = Stops[i].Pose(world);
    }

    public override void _Process(double dt)
    {
        for (int i = 0; i < rotors.Count; i++)
        {
            rotors[i].RotateZ((float)(dt * (.62 + .065 * i)));
        }
    }

    // Assemble all static details on each foundation into one draw call.
    public void block(Vector3 c, Vector3 size, Color tint)
    {
        Vector3 r = Vector3.Right * size.X * .5f;
        Vector3 v = Vector3.Up * size.Y * .5f;
        Vector3 u = Vector3.Back * size.Z * .5f;
        for (int n = 0; n < 2; n++)
        {
            _quad(c + r + v + u, c + r - v + u, c + r - v - u, c + r + v - u, tint);
            _quad(c + r + v + u, c + r + v - u, c - r + v - u, c - r + v + u, tint);
            _quad(c + r + v + u, c - r + v + u, c - r - v + u, c + r - v + u, tint);
            r = -r;
            u = -u;
            v = -v;
        }
    }

    public void signs(Node3D parent, string words, double height, double scale_factor, double angle)
    {
        Label3D label = new Label3D();
        label.Text = words;
        label.Font = GD.Load<FontFile>("res://assets/fonts/BarlowCondensed-BlackItalic.ttf");
        label.FontSize = 96;
        label.PixelSize = (float)scale_factor;
        label.OutlineSize = 12;
        label.Modulate = new Color("ffe4ac");
        label.Position = new Vector3(0, (float)height, 0);
        label.Rotation = label.Rotation with { Y = (float)angle };
        label.VisibilityRangeEnd = 155.0f;
        parent.AddChild(label);
    }

    public void district()
    {
        ReadOnlySpan<Color> colors = [RUST, OCEAN, DUCK, ZINC, RUST];
        string[] names = ["PARTS", "SERVICE", "FUEL", "CAFE", "POST"];
        for (int i = 0; i < District.SHOPS.Count; i++)
        {
            Vector2 lot = District.SHOPS[i].AsVector2();
            Color color = colors[i];
            batch.Begin(Mesh.PrimitiveType.Triangles);
            block(new Vector3(0, 1.64f, 0), new Vector3(11.6f, 4.5f, 9.6f), color);
            foreach (double face in new double[] { -1.0, 1.0 })
            {
                for (int k = -19; k < 20; k++)
                {
                    block(new Vector3((float)(k * .3), 1.8f, (float)(face * 4.82)), new Vector3(.045f, 4.0f, .047f), color.Darkened(.19f));
                }
                block(new Vector3(0, .25f, (float)(face * 4.86)), new Vector3(11.8f, .6f, .18f), CEMENT);
                block(new Vector3(0, 3.66f, (float)(face * 4.87)), new Vector3(11.9f, .12f, .23f), ZINC);
                foreach (double dx in new double[] { -5.6, 5.6 })
                {
                    _pole(new Vector3((float)dx, 0.0f, (float)(face * 4.98)), new Vector3((float)dx, 3.85f, (float)(face * 4.98)), .1, DesertCamp.IRON);
                }
                for (int vent = 0; vent < 3; vent++)
                {
                    double x = vent * 2.25 - 2.25;
                    block(new Vector3((float)x, 2.6f, (float)(face * 4.9)), new Vector3(1.9f, .76f, .15f), DesertCamp.IRON);
                    for (int blade = 0; blade < 6; blade++)
                    {
                        block(new Vector3((float)x, (float)(2.32 + .112 * blade), (float)(face * 5.0)), new Vector3(1.78f, .054f, .13f), ZINC);
                    }
                }
                for (int j = 0; j < 3; j++)
                {
                    double x = 1.2 + j * 1.09;
                    block(new Vector3((float)x, .45f, (float)(face * 5.5)), new Vector3(1.0f, 1.24f, .79f), DesertCamp.IRON);
                    for (int k = 0; k < 7; k++)
                    {
                        block(new Vector3((float)x, (float)(.17 + k * .13), (float)(face * 5.91)), new Vector3(.83f, .07f, .085f), color.Lightened(.12f));
                    }
                }
            }
            for (int k = -16; k < 17; k++)
            {
                block(new Vector3(5.81f, 1.8f, (float)(k * .29)), new Vector3(.05f, 4.0f, .042f), color.Darkened(.22f));
            }
            block(new Vector3(0, 3.98f, 0), new Vector3(12.5f, .23f, 10.4f), DesertCamp.IRON);
            block(new Vector3(-2.0f, 4.55f, -2.0f), new Vector3(2.0f, 1.0f, 2.0f), ZINC);
            for (int k = 0; k < 8; k++)
            {
                block(new Vector3(-2.0f, (float)(4.24 + .075 * k), -3.03f), new Vector3(1.7f, .042f, .07f), DesertCamp.IRON);
            }
            foreach (double side in new double[] { -1.0, 1.0 })
            {
                block(new Vector3(5.98f, 1.72f, (float)(side * 2.7)), new Vector3(.3f, 1.85f, 3.16f), DesertCamp.DUCK);
                block(new Vector3(6.15f, 1.72f, (float)(side * 2.7)), new Vector3(.075f, 1.6f, 2.96f), GLASS);
                block(new Vector3(6.2f, 1.72f, (float)(side * 2.7)), new Vector3(.1f, 1.7f, .075f), ZINC);
                _pole(new Vector3(6.45f, -1.0f, (float)(side * 4.55)), new Vector3(6.45f, 3.22f, (float)(side * 4.55)), .092);
            }
            block(new Vector3(6.18f, 3.26f, 0), new Vector3(1.5f, .14f, 9.8f), color.Lightened(.22f));
            block(new Vector3(5.93f, 1.15f, 0), new Vector3(.35f, 2.4f, 1.28f), DesertCamp.IRON);
            block(new Vector3(5.96f, 4.4f, 0), new Vector3(.14f, 1.52f, 8.8f), DesertCamp.IRON);
            MeshInstance3D b = _place(District.GARAGE + lot);
            b.MaterialOverride = siding;
            b.Rotation = b.Rotation with { Y = (float)(lot.X > 0.0 ? Math.PI : 0.0) };
            signs(b, names[i], 4.4, .012, Math.PI * .5);
            var shopSign = b.GetChild<Node3D>(-1);
            shopSign.Position = shopSign.Position with { X = (float)6.048 };
        }
        batch.Begin(Mesh.PrimitiveType.Triangles);
        foreach (double side in new double[] { -1.0, 1.0 })
        {
            foreach (double z in new double[] { -5.0, 5.0 })
            {
                _pole(new Vector3((float)(5.0 * side), -1.0f, (float)z), new Vector3((float)(5.0 * side), 5.4f, (float)z), .18, ZINC);
                for (int i = 0; i < 4; i++)
                {
                    _pole(new Vector3((float)(5.0 * side), (float)(.35 * i), (float)z), new Vector3((float)(5.0 * side), (float)(.35 * i + .25), (float)z), .19, i % 2 != 0 ? SUN : DesertCamp.IRON);
                }
            }
            foreach (int z in new int[] { -3, 3 })
            {
                block(new Vector3((float)(5 * side), 1.0f, z), new Vector3(.97f, 2.25f, .85f), DesertCamp.FLAME);
                block(new Vector3((float)(4.5 * side), 1.5f, z), new Vector3(.06f, .47f, .61f), GLASS);
            }
            block(new Vector3((float)(side * 4.5), 5.2f, 0), new Vector3(.22f, .16f, 8.0f), DesertCamp.DUCK);
        }
        block(new Vector3(0, 5.68f, 0), new Vector3(12.0f, .67f, 12.0f), DesertCamp.OCEAN);
        block(new Vector3(0, 5.43f, 0), new Vector3(12.1f, .125f, 12.1f), SUN);
        MeshInstance3D awning = _place(District.GARAGE);
        awning.MaterialOverride = siding;
        foreach (double z in new double[] { -3.1, 3.1 })
        {
            OmniLight3D lamp = new OmniLight3D();
            lamp.Position = new Vector3(0, 4.82f, (float)z);
            lamp.OmniRange = 10.0f;
            lamp.LightColor = new Color("ffd3a0");
            lamp.DistanceFadeEnabled = true;
            lamp.DistanceFadeBegin = 75.0f;
            poles.Add(lamp);
            awning.AddChild(lamp);
        }
        signs(awning, "COPPER  WELLS    /    SERVICE", 6.42, .009, Math.PI);
        var serviceSign = awning.GetChild<Node3D>(-1);
        serviceSign.Position = serviceSign.Position with { Z = (float)(-5.9) };
        for (int j = 0; j < District.CRUSHERS.Count; j++)
        {
            batch.Begin(Mesh.PrimitiveType.Triangles);
            double height = j != 0 ? 13.0 : 21.0;
            for (int level = 0; level < (int)height - 3; level += 4)
            {
                foreach (double side in new double[] { -1.0, 1.0 })
                {
                    foreach (double face in new double[] { -1.0, 1.0 })
                    {
                        Vector3 foot = new Vector3((float)(3.0 * side), level, (float)(3.0 * face));
                        _pole(foot - Vector3.Up, foot + Vector3.Up * 4.0f, .24, RUST);
                        _pole(foot, new Vector3((float)(-3.0 * side), (float)(level + 4.0), (float)(3.0 * face)), .095, ZINC);
                        _pole(foot, new Vector3((float)(3.0 * side), (float)(level + 4.0), (float)(-3.0 * face)), .095, ZINC);
                    }
                }
                block(new Vector3(0, (float)(level + 4.0), 0), new Vector3(7.0f, .24f, 7.0f), DesertCamp.IRON);
            }
            for (int i = 0; i < 16; i++)
            {
                double a = Math.Tau * i / 16.0;
                double b = Math.Tau * (i + 1) / 16.0;
                Vector3 r = new Vector3((float)Math.Sin(a), 0.0f, (float)Math.Cos(a));
                Vector3 q = new Vector3((float)Math.Sin(b), 0.0f, (float)Math.Cos(b));
                _quad(r * .95f + Vector3.Up * 4.0f, q * .95f + Vector3.Up * 4.0f, q * 2.8f + Vector3.Up * 8.0f, r * 2.8f + Vector3.Up * 8.0f, RUST);
                _quad(r * 2.8f + Vector3.Up * 8.0f, q * 2.8f + Vector3.Up * 8.0f, q * 2.8f + Vector3.Up * (float)height, r * 2.8f + Vector3.Up * (float)height, CEMENT);
                _pole(r * 2.85f + Vector3.Up * 8.0f, r * 2.85f + Vector3.Up * (float)height, .067, DesertCamp.IRON);
            }
            block(new Vector3(0, (float)height, 0), new Vector3(7.3f, .45f, 7.3f), SUN);
            block(new Vector3(0, (float)(height + 1.55), 0), new Vector3(4.0f, 2.8f, 4.0f), RUST);
            block(new Vector3(0, (float)(height + 2.0), 0), new Vector3(4.1f, .75f, 4.1f), GLASS);
            _place(District.MINE + District.CRUSHERS[j].AsVector2()).MaterialOverride = siding;
        }
        batch.Begin(Mesh.PrimitiveType.Triangles);
        Vector3 corner = new(-17, 13, 11);
        foreach (var (from, to) in new[] { (new Vector3(-17, 20, -11), corner), (corner, new Vector3(17, 13, 11)) })
        {
            Vector3 normal = (to - from).Cross(Vector3.Up).Normalized();
            foreach (double side in new double[] { -1.0, 1.0 })
            {
                Vector3 a = from + (float)side * normal;
                Vector3 b = to + (float)side * normal;
                _pole(a, b, .18, RUST);
                _pole(a + Vector3.Up, b + Vector3.Up, .09, SUN);
                for (int i = 0; i < 20; i++)
                {
                    Vector3 p = a.Lerp(b, (float)(i * .05));
                    _pole(p, a.Lerp(b, (float)((i + 1) * .05)) + Vector3.Up, .068);
                    _pole(p, p - normal * (float)side * 2.0f, .19, ZINC);
                }
            }
        }
        _place(District.MINE);
        for (int j = 0; j < 6; j++)
        {
            foreach (double side in new double[] { -1.0, 1.0 })
            {
                _beacon(District.PARK + new Vector2((float)(8.0 * side), (float)(34.0 + 57.0 * j)), j, side > 0.0 ? DesertCamp.FLAME : DesertCamp.DUCK);
            }
            batch.Begin(Mesh.PrimitiveType.Triangles);
            block(new Vector3(0, .36f, 0), new Vector3(1.3f, .97f, 1.04f), SUN);
            foreach (double side in new double[] { -.51, .51 })
            {
                block(new Vector3((float)side, .39f, 0), new Vector3(.11f, 1.0f, 1.11f), DesertCamp.IRON);
            }
            _pole(Vector3.Zero, Vector3.Up * 3.8f, .05);
            _quad(Vector3.Up * 3.8f, new Vector3(1.16f, 3.8f, 0), new Vector3(1.16f, 3.1f, 0), Vector3.Up * 3.1f, DesertCamp.OCEAN);
            crates.Add(_place(Vector2.Zero));
        }
    }

    public void salvage(RideGame g)
    {
        if (g.atlas.caches.Length == 0)
        {
            return;
        }
        for (int i = 0; i < crates.Count; i++)
        {
            Vector2 at = g.atlas.caches[i];
            Node3D item = crates[i];
            item.Visible = g.atlas.local(g) && (g.atlas.parts & (1 << i)) == 0;
            if (item.Visible && (item.Position.X != at.X || item.Position.Z != at.Y))
            {
                item.Position = new Vector3(at.X, (float)g.sand.@base(at.X, at.Y), at.Y);
            }
        }
    }
}
