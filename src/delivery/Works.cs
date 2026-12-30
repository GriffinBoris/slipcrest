#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Delivery;
using Slipcrest.Rendering.Effects;
using Slipcrest.Simulation.Vehicles;

namespace Slipcrest.Runtime;

public partial class Works : Outposts
{
    public static readonly Color OIL = new Color("252425");
    public static readonly Color TIN = new Color("94a5a3");
    public static readonly Color PIPE = new Color("4d5a58");
    public static readonly Color JADE = new Color("297a7f");
    public static readonly Color PAINT = new Color("e45e29");
    public static readonly Color CLOTH = new Color("fff2cd");
    public static readonly Color TIMBER = new Color("815539");
    public static readonly Color Brass = new Color("d69437");
    public ShaderMaterial enamel = new ShaderMaterial();
    public ShaderMaterial textile = new ShaderMaterial();
    public ShaderMaterial liquid = new ShaderMaterial();
    public MeshInstance3D water;
    public Node3D jet;
    public Node3D servo;
    public MeshInstance3D counter;
    public Node3D pump;
    public GArray buckets = new GArray();
    public StandardMaterial3D water_lamp;
    public Node3D mine_parts;
    public VehicleRig support;
    public Machine chassis;
    public DeliveryRoute route;
    private readonly List<Vector3> obstacles = new();
    public Sand sand;
    public RandomNumberGenerator rng = new RandomNumberGenerator();
    public static readonly FontFile BOLD_FONT = GD.Load<FontFile>("res://assets/fonts/BarlowCondensed-BlackItalic.ttf");
    public MultiMesh plume = new MultiMesh();
    public Node3D ring;
    public Node3D tag_flags;

    public override void _Ready()
    {
        SetProcess(false);
    }

    public void start(RideGame g, DeliveryRoute job)
    {
        route = job;
        sand = g.sand;
        rng.Seed = 451004;
        enamel.Shader = GD.Load<Shader>("res://shaders/enamel.gdshader");
        enamel.SetShaderParameter("ash", GD.Load<Texture2D>("res://assets/study/shoal_albedo.jpg"));
        enamel.SetShaderParameter("grit", GD.Load<Texture2D>("res://assets/sand/grain.jpg"));
        textile.Shader = GD.Load<Shader>("res://shaders/sock.gdshader");
        liquid.Shader = GD.Load<Shader>("res://shaders/trough.gdshader");
        liquid.SetShaderParameter("surface_pattern", GD.Load<Texture2D>("res://assets/sand/minerals.jpg"));
        servo = g.outposts.rotors[0].As<Node3D>();
        g.outposts.SetProcess(false);
        obstacles.Clear();
        obstacles.Add(new Vector3(23.0f, 47.0f, 2.05f));
        obstacles.Add(new Vector3(26.0f, 54.0f, 2.8f));
        cistern();
        watering();
        stockyard();
        works();
        lines();
        road_signs();
        planting();
        playfield();
        motocross();
        traffic();
        route.Obstacles = obstacles.ToArray();
        g.life.water_job = job;
        render_live(g, 0.0);
    }

    public Vector3 at(Vector2 p) => at(p, 0.0);
    public Vector3 at(Vector2 p, double level)
    {
        return new Vector3(p.X, (float)(sand.@base(p.X, p.Y) + level), p.Y);
    }

    public void begin()
    {
        batch.Clear();
        batch.Begin(Mesh.PrimitiveType.Triangles);
    }

    public MeshInstance3D finish(Vector3 location) => finish(location, enamel);
    public MeshInstance3D finish(Vector3 location, Material mat) => finish(location, mat, 380.0);
    public MeshInstance3D finish(Vector3 location, Material mat, double reach)
    {
        _finish(batch, mat);
        MeshInstance3D node = (MeshInstance3D)GetChild(-1);
        node.Position = location;
        node.VisibilityRangeEnd = (float)reach;
        batch.Clear();
        return node;
    }

    public void tube(Vector3 c, double r, double h, Color shade) => tube(c, r, h, shade, 32);
    public void tube(Vector3 c, double r, double h, Color shade, int n) => tube(c, r, h, shade, n, -1.0);
    public void tube(Vector3 c, double r, double h, Color shade, int n, double top) => tube(c, r, h, shade, n, top, true);
    public void tube(Vector3 c, double r, double h, Color shade, int n, double top, bool cap)
    {
        double t = top < 0.0 ? r : top;
        for (int i = 0; i < n; i++)
        {
            Vector3 a = Vector3.Back.Rotated(Vector3.Up, (float)(Math.Tau * i / n));
            Vector3 b = Vector3.Back.Rotated(Vector3.Up, (float)(Math.Tau * (i + 1) / n));
            Vector3 u = c + Vector3.Up * (float)h;
            _quad(c + a * (float)r, c + b * (float)r, u + b * (float)t, u + a * (float)t, shade);
            if (cap)
            {
                _quad(u, u + a * (float)t, u + b * (float)t, u, shade);
                _quad(c, c + b * (float)r, c + a * (float)r, c, shade);
            }
        }
    }

    public void type_on(Node3D node, string words, Vector3 p, double h) => type_on(node, words, p, h, Math.PI);
    public void type_on(Node3D node, string words, Vector3 p, double h, double yaw) => type_on(node, words, p, h, yaw, CLOTH);
    public void type_on(Node3D node, string words, Vector3 p, double h, double yaw, Color color)
    {
        Label3D t = new Label3D();
        t.Text = words;
        t.Font = BOLD_FONT;
        t.FontSize = 104;
        t.OutlineSize = 0;
        t.PixelSize = (float)(h / 79.0);
        t.Shaded = true;
        t.DoubleSided = false;
        t.Modulate = color;
        t.Position = p;
        t.Rotation = t.Rotation with { Y = (float)yaw };
        t.VisibilityRangeEnd = 153.0f;
        node.AddChild(t);
    }

    public void cistern()
    {
        Vector3 c = at(new Vector2(26.0f, 54.0f));
        begin();
        foreach (double x in new double[] { -1.44, 1.44 })
        {
            foreach (double z in new double[] { -1.44, 1.44 })
            {
                Vector3 a = new Vector3((float)x, 0.0f, (float)z);
                block(a + Vector3.Down * .66f, new Vector3(.72f, 2.35f, .72f), Outposts.CEMENT);
                block(a + Vector3.Up * .58f, new Vector3(.54f, .20f, .54f), Outposts.RUST);
                _pole(a, a + Vector3.Up * 6.5f, .166, PIPE);
                foreach (int k in new int[] { 0, 1 })
                {
                    Vector3 foot = a + Vector3.Up * (float)(.63 + k * 2.81);
                    Vector3 q = x * z > 0 ? foot * new Vector3(-1, 1, 1) : foot * new Vector3(1, 1, -1);
                    _pole(foot, q, .069, Outposts.ZINC);
                    _pole(foot, q + Vector3.Up * 2.81f, .052, Outposts.RUST);
                    _pole(q, foot + Vector3.Up * 2.81f, .052, Outposts.RUST);
                }
            }
        }
        tube(new Vector3(0, 6.12f, 0), 2.72, .23, PIPE, 48);
        tube(new Vector3(0, 6.35f, 0), 2.24, 3.88, TIN, 64);
        for (int j = 0; j < 64; j++)
        {
            Vector3 rim = new Vector3(0.0f, (float)(6.36 + j * .061), 0.0f);
            tube(rim, 2.247, .029, j is >= 18 and < 41 ? JADE : new Color("a5afa7"), 64, 2.27, false);
            tube(rim + Vector3.Up * .029f, 2.27, .032, j is >= 18 and < 41 ? new Color("2f6c6f") : TIN, 64, 2.247, false);
        }
        foreach (double h in new double[] { 6.34, 6.56, 7.42, 8.87, 9.85, 10.23 })
        {
            tube(new Vector3(0, (float)h, 0), 2.314, .064, PIPE, 64, -1.0, false);
        }
        tube(new Vector3(0, 10.3f, 0), 2.5, .85, Outposts.RUST, 48, .31);
        for (int i = 0; i < 24; i++)
        {
            Vector3 radial = Vector3.Back.Rotated(Vector3.Up, (float)(Math.Tau * i / 24.0));
            _pole(radial * 2.49f + Vector3.Up * 10.32f, radial * .24f + Vector3.Up * 11.17f, .026, new Color("ae6441"));
            if (i % 2 == 0)
            {
                Vector3 foot = radial * 2.62f + Vector3.Up * 6.29f;
                _pole(foot, foot + Vector3.Up * 1.04f, .028, Outposts.ZINC);
                _pole(foot + Vector3.Up * 1.04f, radial.Rotated(Vector3.Up, (float)(Math.PI / 6.0)) * 2.62f + Vector3.Up * 7.33f, .031, Outposts.ZINC);
            }
        }
        tube(new Vector3(0, 11.1f, 0), .238, .43, PIPE);
        tube(new Vector3(0, 11.53f, 0), .34, .14, TIN, 24, .09);
        _pole(new Vector3(0.0f, -.51f, 0.0f), Vector3.Up * 6.39f, .22, Outposts.RUST);
        for (int j = 0; j < 8; j++)
        {
            tube(Vector3.Up * (float)(.52 + j * .72), .275, .086, PIPE, 16);
        }
        foreach (double x in new double[] { -.24, .24 })
        {
            _pole(new Vector3((float)x, -.3f, -2.74f), new Vector3((float)x, 7.48f, -2.74f), .045, Brass);
        }
        for (int j = 0; j < 22; j++)
        {
            Vector3 pt = new Vector3(-.26f, (float)(.19 + j * .318), -2.74f);
            _pole(pt, pt + Vector3.Right * .52f, .036, Brass);
        }
        block(new Vector3(0, 8.19f, -2.32f), new Vector3(3.45f, 1.13f, .1f), JADE);
        MeshInstance3D tower = finish(c);
        type_on(tower, "REDWIND", new Vector3(0, 8.2f, -2.39f), .68);
        type_on(tower, "07", new Vector3(-2.31f, 8.21f, 0), .76, -Math.PI * .5);
        // Elevated pipes are jointed to the tower, pump and valve.
        begin();
        Vector3 post = at(new Vector2(23, 47)) - c;
        _pole(Vector3.Up * 3.0f, post + Vector3.Up * 3.0f, .083, PIPE);
        _pole(post + Vector3.Up * 3.0f, post - Vector3.Up * .4f, .097, Outposts.RUST);
        for (int i = 0; i < 4; i++)
        {
            tube(post + Vector3.Up * (float)(.43 + .7 * i), .15, .083, PIPE, 18);
        }
        finish(c, enamel, 170.0);
        begin();
        Vector3 shaft = Vector3.Up * 3.4f;
        _pole(shaft, shaft + Vector3.Up * 6.3f, .048, Brass);
        tube(shaft, .16, .3, PAINT, 18);
        tube(shaft + Vector3.Up * .27f, .13, .076, TIN, 18);
        pump = finish(c + post, enamel, 180.0);
        begin();
        Vector3 rod = new Vector3(0.0f, .23f, 0.0f);
        _pole(new Vector3(-.22f, 0.0f, 0.0f), new Vector3(.22f, 0.0f, 0.0f), .06, OIL);
        _pole(rod, Vector3.Zero, .056, PAINT);
        counter = finish(c + post + Vector3.Up * 9.66f, enamel, 155.0);
    }

    public void watering()
    {
        Vector3 c = at(new Vector2(23.78f, 41.86f));
        begin();
        foreach (double x in new double[] { -1.99, -.75, .75, 1.99 })
        {
            block(new Vector3((float)x, -.24f, 0), new Vector3(.33f, .97f, 1.39f), TIMBER);
            block(new Vector3((float)x, .13f, 0), new Vector3(.4f, .14f, 1.49f), TIMBER);
        }
        foreach (double z in new double[] { -.62, .62 })
        {
            block(new Vector3(0, .48f, (float)z), new Vector3(4.94f, .59f, .11f), TIN);
            foreach (double y in new double[] { .27, .56, .77 })
            {
                block(new Vector3(0, (float)y, (float)z), new Vector3(4.98f, .052f, .154f), PIPE);
            }
            foreach (double x in new double[] { -2.34, -1.2, 0.0, 1.2, 2.34 })
            {
                block(new Vector3((float)x, .5f, (float)(z * 1.13)), new Vector3(.061f, .59f, .048f), Outposts.RUST);
            }
        }
        foreach (double x in new double[] { -2.42, 2.42 })
        {
            block(new Vector3((float)x, .48f, 0), new Vector3(.11f, .61f, 1.32f), TIN);
        }
        block(new Vector3(0, .22f, 0), new Vector3(4.92f, .15f, 1.25f), OIL);
        Vector3 a = new Vector3(1.72f, 1.52f, 1.1f);
        Vector3 b = at(new Vector2(23.0f, 47.0f), 1.52) - c;
        _pole(a, b, .089, Outposts.RUST);
        _pole(a, new Vector3(1.72f, 1.52f, 0), .082, PIPE);
        _pole(a, a - Vector3.Up * 2.34f, .082, Outposts.RUST);
        _pole(new Vector3(1.72f, 1.61f, 0), new Vector3(1.72f, 1.28f, 0), .081, Outposts.RUST);
        tube(new Vector3(1.72f, 1.29f, 0), .108, .065, TIN, 18);
        _pole(a, a + Vector3.Up * .32f, .033, Brass);
        tube(a + Vector3.Up * .29f, .216, .048, PAINT, 22, -1.0, false);
        for (int i = 0; i < 6; i++)
        {
            _pole(a + Vector3.Up * .31f, a + Vector3.Up * .31f + Vector3.Back.Rotated(Vector3.Up, (float)(Math.Tau * i / 6.0)) * .22f, .019, PAINT);
        }
        MeshInstance3D bin = finish(c, enamel, 170.0);
        type_on(bin, "WATER   /   07", new Vector3(-.6f, .42f, -.72f), .16, Math.PI, OIL);
        for (int i = 0; i < 5; i++)
        {
            obstacles.Add(new Vector3((float)(c.X - 2.0 + i), c.Z, 1.04f));
        }
        begin();
        _quad(new Vector3(-2.38f, 0, -.578f), new Vector3(2.38f, 0, -.578f), new Vector3(2.38f, 0, .578f), new Vector3(-2.38f, 0, .578f), Colors.White);
        water = finish(c, liquid, 140.0);
        water.CastShadow = GeometryInstance3D.ShadowCastingSetting.Off;
        begin();
        for (int i = 0; i < 24; i++)
        {
            Vector3 e = new Vector3((float)Math.Cos(i * 2.4), 0.0f, (float)Math.Sin(i * 2.4));
            double h = i % 5 * .025;
            _pole(e * .014f + Vector3.Up * .12f, e * .061f + Vector3.Up * (float)(1.0 + h), .01, new Color("bfe4de"));
        }
        StandardMaterial3D stream = new StandardMaterial3D();
        stream.Roughness = .11f;
        stream.AlbedoColor = new Color("c8e1da99");
        stream.Transparency = BaseMaterial3D.TransparencyEnum.Alpha;
        jet = finish(c + new Vector3(1.72f, 1.29f, 0), stream, 86.0);
        jet.Rotation = jet.Rotation with { X = (float)Math.PI };
        begin();
        block(new Vector3(0, 1.02f, 0), new Vector3(.68f, 2.4f, .42f), PIPE);
        block(new Vector3(0, 1.37f, -.23f), new Vector3(.61f, 1.36f, .12f), PAINT);
        for (int k = 0; k < 9; k++)
        {
            block(new Vector3(0, (float)(.9 + .037 * k), -.305f), new Vector3(.46f, .016f, .047f), OIL);
        }
        block(new Vector3(0, 1.49f, -.30f), new Vector3(.46f, .3f, .027f), OIL);
        block(new Vector3(0, 2.23f, 0), new Vector3(.81f, .11f, .57f), TIN);
        MeshInstance3D cabinet = finish(at(new Vector2(21.16f, 45.2f)), enamel, 148.0);
        type_on(cabinet, "PUMP  07", new Vector3(0, 1.84f, -.321f), .122);
        water_lamp = new StandardMaterial3D();
        water_lamp.EmissionEnabled = true;
        begin();
        block(new Vector3(0, 1.51f, -.334f), new Vector3(.34f, .12f, .034f), CLOTH);
        finish(cabinet.Position, water_lamp, 97.0);
        obstacles.Add(new Vector3(21.16f, 45.2f, .68f));
    }

    public void drum(double x, double z, double y, Color hue)
    {
        Vector3 p = new Vector3((float)x, (float)y, (float)z);
        tube(p, .32, .934, hue, 20);
        foreach (double k in new double[] { 0.0, .27, .62, .92 })
        {
            tube(p + Vector3.Up * (float)k, .334, .028, PIPE, 20);
        }
        tube(p + Vector3.Up * .31f, .323, .18, new Color("d5bb91"), 20, -1.0, false);
        tube(p + new Vector3(.14f, .934f, .14f), .042, .034, Brass, 8);
    }

    public void crate(Vector3 p)
    {
        block(p + Vector3.Up * .36f, new Vector3(1.05f, .7f, .84f), new Color("ad7c4a"));
        foreach (double i in new double[] { -.45, .45 })
        {
            foreach (double j in new double[] { -.42, .42 })
            {
                block(p + new Vector3((float)i, .39f, (float)j), new Vector3(.12f, .78f, .072f), TIMBER);
            }
        }
        foreach (double x in new double[] { -.31, .31 })
        {
            block(p + new Vector3((float)x, .39f, 0.0f), new Vector3(.046f, .69f, .855f), OIL);
        }
        foreach (double z in new double[] { -.26, 0.0, .26 })
        {
            block(p + new Vector3(0, .72f, (float)z), new Vector3(1.06f, .09f, .242f), new Color("d1a06e"));
        }
    }

    public void stockyard()
    {
        foreach (double right in new double[] { -1.0, 1.0 })
        {
            begin();
            foreach (double z in new double[] { -28.0, -10.0, 10.0, 28.0 })
            {
                double x = right * 8.0;
                crate(new Vector3((float)x, 0, (float)z));
                crate(new Vector3((float)x, 0, (float)(z + 1.05)));
                if (z < 0)
                {
                    crate(new Vector3((float)x, .76f, (float)(z + .35)));
                }
                drum(x - 1.0 * right, z, -.02, JADE);
                drum(x - 1.0 * right, z + .83, -.02, PAINT);
                for (int j = 0; j < 4; j++)
                {
                    Vector3 p = new Vector3((float)(x - 1.55 * right), (float)(.3 * j), (float)(z + 2.0));
                    tube(p, .484, .31, OIL, 26, -1.0, false);
                    foreach (double h in new double[] { 0.0, .27 })
                    {
                        tube(p + Vector3.Up * (float)h, .47, .051, new Color("373336"), 26, .26, false);
                    }
                    tube(p, .26, .31, new Color("191815"), 20, -1.0, false);
                }
                for (int j = 0; j < 3; j++)
                {
                    obstacles.Add(new Vector3((float)(-214.0 + x - 1.0 * right), (float)(-238.0 + z + j), 1.16f));
                }
            }
            foreach (double z in new double[] { -6.7, 6.7 })
            {
                double x = right * 4.07;
                tube(new Vector3((float)x, 0, (float)z), .20, .26, Outposts.CEMENT, 16);
                for (int j = 0; j < 6; j++)
                {
                    tube(new Vector3((float)x, (float)(.21 + j * .17), (float)z), .092, .17, j % 2 != 0 ? Outposts.SUN : OIL, 16);
                }
                _pole(new Vector3((float)x, 0.0f, (float)z), new Vector3((float)x, 4.0f, (float)z), .046, DesertCamp.IRON);
            }
            finish(at(CopperRun.STOPS[0].AsVector2()), enamel, 178.0);
        }
        begin();
        foreach (double x in new double[] { -3.3, 3.3 })
        {
            _pole(new Vector3((float)x, 0.0f, -5.25f), new Vector3((float)x, 5.28f, -5.25f), .044, PIPE);
            _pole(new Vector3((float)x, 4.4f, -5.32f), new Vector3((float)x, 4.4f, -6.34f), .044, PIPE);
            foreach (double z in new double[] { -4.0, 4.0 })
            {
                Vector3 u = new Vector3((float)(x * 1.14), 1.84f, (float)z);
                _pole(u, u + Vector3.Up * .63f, .226, Outposts.RUST);
                block(u + Vector3.Up * .66f, new Vector3(.52f, .16f, .55f), Outposts.ZINC);
                for (int j = 0; j < 17; j++)
                {
                    double t = j * Math.Tau / 17.0;
                    double b = t + Math.Tau / 17.0;
                    Vector3 shift = new Vector3(0.0f, -.14f, (float)(.51 * Math.Sign(z)));
                    _pole(u + shift + new Vector3((float)(.17 * Math.Cos(t)), (float)(.74 * Math.Sin(t)), 0), u + shift + new Vector3((float)(.17 * Math.Cos(b)), (float)(.74 * Math.Sin(b)), 0), .032, OIL);
                }
            }
        }
        block(new Vector3(0, 6.46f, -5.7f), new Vector3(11.91f, 1.275f, .18f), new Color("213e41"));
        block(new Vector3(0, 7.11f, -5.7f), new Vector3(12.21f, .087f, .34f), Brass);
        block(new Vector3(0, 4.5f, -6.03f), new Vector3(5.15f, .7f, .14f), PAINT);
        MeshInstance3D bay = finish(at(CopperRun.STOPS[0].AsVector2()));
        type_on(bay, "DISPATCH    /    01", new Vector3(0, 4.51f, -6.124f), .393);
        foreach (int i in new int[] { -1, 1 })
        {
            sock(CopperRun.STOPS[0].AsVector2() + new Vector2((float)(6.0 * i), -27.0f));
        }
        sock(new Vector2(10.0f, 48.0f));
        sock(new Vector2(331.0f, 342.0f));
        sock(new Vector2(-493.0f, 395.0f));
    }

    public void sock(Vector2 p)
    {
        Vector3 a = at(p);
        begin();
        _pole(Vector3.Down, Vector3.Up * 6.17f, .062, Outposts.ZINC);
        tube(Vector3.Up * 5.64f, .089, .59, Outposts.RUST, 12);
        for (int k = 0; k < 3; k++)
        {
            _pole(Vector3.Up * 6.0f, new Vector3((float)(.34 * Math.Cos(k * Math.Tau / 3.0)), (float)(6.0 + .34 * Math.Sin(k * Math.Tau / 3.0)), .58f), .01, DesertCamp.IRON);
        }
        finish(a, enamel, 231.0);
        begin();
        for (int j = 0; j < 6; j++)
        {
            for (int i = 0; i < 12; i++)
            {
                Vector3 d = Vector3.Right.Rotated(Vector3.Back, (float)(Math.Tau * i / 12.0));
                Vector3 e = d.Rotated(Vector3.Back, (float)(Math.Tau / 12.0));
                double r = .34 - j * .035;
                Vector3 k = Vector3.Back * (float)(.58 + j * .38);
                _quad(k + d * (float)r, k + e * (float)r, k + e * (float)(r - .035) + Vector3.Back * .38f, k + d * (float)(r - .035) + Vector3.Back * .38f, j % 2 == 0 ? PAINT : CLOTH);
            }
        }
        MeshInstance3D fabric = finish(a + Vector3.Up * 6.0f, textile, 295.0);
        fabric.Rotation = fabric.Rotation with { Y = -.367f };
    }

    public void works()
    {
        Vector3 c = at(CopperRun.STOPS[2].AsVector2());
        begin();
        // The discharge conveyor physically ends over the loading platform.
        for (int i = 0; i < 3; i++)
        {
            Vector3 p = new Vector3(-17, 3.6f, -11).Lerp(new Vector3(-6.5f, 6.1f, 0), (float)(i * .5));
            foreach (double s in new double[] { -1.0, 1.0 })
            {
                Vector3 q = p + new Vector3((float)(.85 * s), 0.0f, (float)(-.81 * s));
                _pole(new Vector3(q.X, -.24f, q.Z), q + Vector3.Up * .68f, .089, Brass);
                _pole(q, q - new Vector3((float)(.85 * s), 0.0f, (float)(-.81 * s)) * 2.0f, .15, PIPE);
            }
        }
        foreach (double s in new double[] { -1.0, 1.0 })
        {
            Vector3 p = new Vector3(-17, 3.6f, -11) + new Vector3((float)(.85 * s), 0.0f, (float)(-.81 * s));
            Vector3 q = new Vector3(-6.5f, 6.1f, 0) + new Vector3((float)(.85 * s), 0.0f, (float)(-.81 * s));
            _pole(p, q, .18, Outposts.RUST);
            _pole(p + Vector3.Up * .67f, q + Vector3.Up * .67f, .067, Outposts.SUN);
            for (int j = 0; j < 18; j++)
            {
                Vector3 u = p.Lerp(q, (float)(j / 18.0));
                _pole(u, p.Lerp(q, (float)((j + 1) / 18.0)) + Vector3.Up * .67f, .049, PIPE);
                if (s > 0)
                {
                    _pole(u, u - new Vector3(1.7f, 0, -1.62f), .088, OIL);
                }
            }
        }
        foreach (double x in new double[] { -8.7, -4.7 })
        {
            foreach (double z in new double[] { -1.8, 1.8 })
            {
                _pole(new Vector3((float)x, -1.0f, (float)z), new Vector3((float)x, 4.81f, (float)z), .125, PIPE);
                tube(new Vector3((float)x, 0.0f, (float)z), .29, .49, Brass, 12);
            }
        }
        block(new Vector3(-6.7f, 4.44f, 0), new Vector3(4.27f, 1.03f, 4.0f), Outposts.RUST);
        block(new Vector3(-6.7f, 5.01f, 0), new Vector3(4.46f, .16f, 4.2f), Brass);
        tube(new Vector3(-6.7f, 2.82f, 0.0f), .48, 1.14, PIPE, 12, 1.73);
        foreach (double x in new double[] { -5.0, 5.0 })
        {
            block(new Vector3((float)x, 2.71f, -24.0f), new Vector3(.42f, 7.56f, .37f), Outposts.RUST);
            _pole(new Vector3((float)x, 4.0f, -24.0f), new Vector3((float)(x - Math.Sign(x) * 2.0), 6.22f, -24.0f), .104, PIPE);
            for (int j = 0; j < 6; j++)
            {
                block(new Vector3((float)x, (float)(.26 + j * .41), -24.0f), new Vector3(.45f, .37f, .43f), j % 2 != 0 ? Brass : OIL);
            }
        }
        block(new Vector3(0, 6.55f, -24), new Vector3(10.61f, 1.54f, .33f), PIPE);
        block(new Vector3(0, 7.39f, -24.0f), new Vector3(11.0f, .20f, .49f), Outposts.SUN);
        for (int k = 0; k < 4; k++)
        {
            crate(new Vector3(6.1f, 0.0f, (float)(-8.0 + 1.2 * k)));
            drum(-5.6, -5.9 + k, -.06, k % 2 != 0 ? Brass : JADE);
        }
        MeshInstance3D tower = finish(c);
        type_on(tower, "IRON CUT    /    MILL  02", new Vector3(0.0f, 6.57f, -24.19f), .77);
        begin();
        for (int i = 0; i < 36; i++)
        {
            float r = rng.RandfRange(.16f, .29f);
            Vector3 p = new Vector3(rng.RandfRange(-.67f, .67f), (float)(.14 + rng.RandfRange(-.05f, .12f)), rng.RandfRange(-.36f, .36f));
            tube(p, r, r, Outposts.RUST.Lerp(DesertCamp.IRON, rng.Randf()), 6, .07);
        }
        block(new Vector3(0, .12f, 0), new Vector3(1.81f, .24f, 1.06f), OIL);
        block(new Vector3(0, .211f, 0.0f), new Vector3(1.82f, .07f, 1.12f), Brass);
        MeshInstance3D bucket = finish(c, enamel, 158.0);
        buckets.Add(bucket);
        for (int i = 0; i < 11; i++)
        {
            MeshInstance3D obj = new MeshInstance3D();
            obj.Mesh = bucket.Mesh;
            obj.VisibilityRangeEnd = 158.0f;
            AddChild(obj);
            buckets.Add(obj);
        }
        begin();
        for (int i = 0; i < 3; i++)
        {
            crate(new Vector3(.0f, .0f, (float)(1.11 * i)));
        }
        crate(new Vector3(0, .8f, .7f));
        mine_parts = finish(c + new Vector3(-4.56f, 0.0f, 2.6f), enamel, 115.0);
        obstacles.Add(new Vector3((float)(c.X - 6.7), c.Z, 2.62f));
        foreach (double side in new double[] { -1.0, 1.0 })
        {
            obstacles.Add(new Vector3((float)(c.X + side * 5.0), (float)(c.Z - 24.0), .69f));
        }
    }

    public void lines()
    {
        for (int n = 0; n < route.legs.Count; n++)
        {
            Curve2D road = route.legs[n];
            Vector3 last = Vector3.Zero;
            double distance = n != 3 ? 61.0 : 17.0;
            int m = 0;
            double turn = n == 1 ? -1.0 : 1.0;
            // The wire sags with span length. Place poles with the terrain
            // height at each actual lateral offset, not the road centre.
            begin();
            Vector3 @base = at(road.GetPointPosition(0));
            while (distance < road.GetBakedLength() - 41.0)
            {
                Vector2 dir = road.SampleBaked((float)(distance - 1.0)).DirectionTo(road.SampleBaked((float)(distance + 1.0)));
                Vector2 a = road.SampleBaked((float)distance) + dir.Orthogonal() * (float)(7.8 + rand_at(m) * 1.05) * (float)turn;
                Vector3 q = at(a) - @base;
                Vector3 orth = new Vector3(-dir.Y, 0, dir.X);
                if (n < 2 || (n == 2 && m < 9))
                {
                    _pole(q - Vector3.Up * 1.6f, q + Vector3.Up * 7.69f, .152, TIMBER);
                    foreach (double h in new double[] { .3, .71, 7.31 })
                    {
                        tube(q + Vector3.Up * (float)h, .163, .134, DesertCamp.IRON, 10);
                    }
                    Vector3 head = q + Vector3.Up * 7.05f;
                    _pole(head - orth * 1.4f, head + orth * 1.4f, .096, TIMBER);
                    foreach (double side in new double[] { -1.0, 1.0 })
                    {
                        Vector3 start = head + orth * (float)side;
                        _pole(head - Vector3.Up * .69f, start, .047, DesertCamp.IRON);
                        tube(start, .096, .27, new Color("669795"), 10);
                        tube(start + Vector3.Up * .18f, .151, .058, Outposts.ZINC, 10);
                    }
                    Vector3 next = head + Vector3.Up * .24f;
                    if (m > 0)
                    {
                        for (int j = 0; j < 14; j++)
                        {
                            double f = j / 14.0;
                            double g = (j + 1.0) / 14.0;
                            double sag = Math.Min(1.45, last.DistanceTo(next) * .045);
                            Vector3 s = last.Lerp(next, (float)f) - Vector3.Up * 4.0f * (float)f * (float)(1.0 - f) * (float)sag;
                            Vector3 t = last.Lerp(next, (float)g) - Vector3.Up * 4.0f * (float)g * (float)(1.0 - g) * (float)sag;
                            _pole(s, t, .021, OIL);
                        }
                    }
                    last = next;
                    obstacles.Add(new Vector3(a.X, a.Y, .62f));
                }
                foreach (double side in new double[] { -1.0, 1.0 })
                {
                    Vector2 marker = road.SampleBaked((float)distance) + dir.Orthogonal() * 5.7f * (float)side;
                    Vector3 pt = at(marker) - @base;
                    _pole(pt - Vector3.Up * .52f, pt + Vector3.Up * 1.21f, .096, PIPE);
                    tube(pt + Vector3.Up * .89f, .104, .36, n != 3 ? PAINT : JADE, 8);
                    tube(pt + Vector3.Up * 1.14f, .111, .1, CLOTH, 8);
                }
                distance += 32.0 + rand_at(m) * 3.75;
                m += 1;
            }
            finish(@base, enamel, 340.0);
        }
    }

    public double rand_at(int i)
    {
        return Math.Sin(i * 7.32 + .27);
    }

    public void board(Vector2 p, double yaw, string line, string small, Color accent)
    {
        begin();
        foreach (double x in new double[] { -1.35, 1.35 })
        {
            _pole(new Vector3((float)x, -1.0f, 0.0f), new Vector3((float)x, 3.19f, 0), .083, PIPE);
            tube(new Vector3((float)x, .1f, 0.0f), .114, .34, Brass, 14);
        }
        block(new Vector3(0.0f, 2.31f, 0), new Vector3(3.86f, 1.65f, .16f), CLOTH);
        block(new Vector3(0.0f, 2.59f, -.083f), new Vector3(3.75f, .98f, .04f), new Color("1b3335"));
        block(new Vector3(0.0f, 1.84f, -.083f), new Vector3(3.75f, .51f, .04f), accent);
        foreach (double x in new double[] { -1.78, 1.78 })
        {
            foreach (double y in new double[] { 1.7, 2.97 })
            {
                _pole(new Vector3((float)x, (float)y, -.11f), new Vector3((float)x, (float)y, -.145f), .04, TIN);
            }
        }
        MeshInstance3D post = finish(at(p), enamel, 212.0);
        post.Rotation = post.Rotation with { Y = (float)yaw };
        type_on(post, line, new Vector3(0.0f, 2.59f, -.12f), .46);
        type_on(post, small, new Vector3(0.0f, 1.84f, -.12f), .24);
    }

    public void road_signs()
    {
        board(new Vector2(-220, -196), 0.0, "REDWIND", "WIND PUMP    /    0.2 MI", PAINT);
        board(new Vector2(9.0f, 33), 0.0, "REDWIND", "WATER    /    07", JADE);
        board(new Vector2(24.0f, 67.0f), .34, "IRON CUT", "MINE    /    0.3 MI", PAINT);
        board(new Vector2(331.0f, 408.0f), -.3, "RETURN", "COPPER WELLS    /    0.8 MI", PAINT);
        board(new Vector2(-172.0f, 211.0f), -2.05, "SIX PACK", "JUMP LINE    /    0.3 MI", JADE);
        board(new Vector2(-477.0f, 386.0f), 0.0, "SIX PACK", "6 JUMPS    /    KEEP STRAIGHT", JADE);
    }

    public void planting()
    {
        // Reeds only grow in the spill channel just downhill of the trough.
        // A dry seed head and a fresh blade share each bent stem.
        begin();
        Vector2 source = new Vector2(26.8f, 42.0f);
        Vector3 @base = at(source);
        for (int j = 0; j < 126; j++)
        {
            double along = Math.Pow(rng.Randf(), 1.43) * 12.0;
            Vector2 p = source + new Vector2((float)along, (float)(Math.Sin(along * .69) * 1.28 + rng.Randfn() * (.54 + along * .035)));
            Vector3 a = at(p, -.08) - @base;
            double h = rng.RandfRange(.39f, 1.48f) * (1.0 - along * .045);
            for (int i = 0; i < 9; i++)
            {
                Vector3 ray = Vector3.Right.Rotated(Vector3.Up, (float)(rng.Randf() * Math.Tau));
                Vector3 bend = new Vector3(-.08f, 0.0f, .17f) + ray * rng.RandfRange(.11f, .43f);
                Vector3 tip = a + Vector3.Up * (float)h * rng.RandfRange(.62f, 1.01f) + bend;
                Vector3 mid = a.Lerp(tip, .51f) + Vector3.Up * .113f;
                Vector3 side = ray.Cross(Vector3.Up) * .026f;
                Color tone = new Color("a1a342").Lerp(new Color("4e622e"), rng.Randf());
                if (i % 3 == 0)
                {
                    tone = new Color("cd9f50");
                }
                _quad(a - side, a + side, mid + side, mid - side, tone.Darkened(.18f));
                _quad(mid - side, mid + side, tip, tip, tone);
                if (i == 0)
                {
                    _pole(tip, tip + Vector3.Up * .12f, .022, new Color("dfc17e"));
                }
            }
        }
        StandardMaterial3D mat = new StandardMaterial3D();
        mat.VertexColorUseAsAlbedo = true;
        mat.VertexColorIsSrgb = true;
        mat.CullMode = BaseMaterial3D.CullModeEnum.Disabled;
        finish(@base, mat, 121.0);
    }

    public void traffic()
    {
        support = new VehicleRig();
        AddChild(support);
        chassis = new Machine(sand, Machine.TRUCK, new GArray());
        chassis.spawn(route.truck_pos);
        support.setup(chassis, true);
        support.paint(1);
        support.dust(.65);
        MultiMeshInstance3D billboard = new MultiMeshInstance3D();
        billboard.CastShadow = GeometryInstance3D.ShadowCastingSetting.Off;
        QuadMesh face = new QuadMesh();
        ShaderMaterial mist = new ShaderMaterial();
        mist.Shader = GD.Load<Shader>("res://shaders/plume.gdshader");
        face.Material = mist;
        plume.TransformFormat = MultiMesh.TransformFormatEnum.Transform3D;
        plume.UseCustomData = true;
        plume.Mesh = face;
        plume.InstanceCount = 44;
        billboard.Multimesh = plume;
        AddChild(billboard);
    }

    public void truck(RideGame g)
    {
        double t = route.clock;
        Vector2 p = route.truck_pos;
        Vector2 f = route.truck_dir;
        bool near = p.DistanceTo(new Vector2(g.riders[0].As<Machine>().p.X, g.riders[0].As<Machine>().p.Z)) < 282.0;
        support.Visible = near;
        if (!near)
        {
            plume.VisibleInstanceCount = 0;
            return;
        }
        // Fit the axles to four contact patches. Keep the tread angle tied to
        // distance travelled, including when yielding to a stopped rider.
        Vector2 tangent = f.Orthogonal();
        Vector2 fore = p + f * 1.44f;
        Vector2 aft = p - f * 1.44f;
        double a = sand.height(fore.X, fore.Y);
        double b = sand.height(aft.X, aft.Y);
        double l = sand.height(p.X + tangent.X, p.Y + tangent.Y);
        double r = sand.height(p.X - tangent.X, p.Y - tangent.Y);
        Vector3 nose = new Vector3(f.X, (float)((a - b) / 2.88), f.Y).Normalized();
        Vector3 side = new Vector3(tangent.X, (float)((l - r) * .5), tangent.Y).Normalized();
        Vector3 up = nose.Cross(side).Normalized();
        chassis.p = new Vector3(p.X, (float)((a + b + r + l) * .25), p.Y) + up * (float)chassis.com;
        chassis.basis = new Basis(up.Cross(nose), up, nose);
        chassis.v = nose * (float)route.truck_speed;
        chassis.steer = !route.tagging ? -.79 * f.AngleTo(route.heading(route.truck_s + 3.0)) : 0.0;
        chassis.brake = route.waiting ? 1.0 : 0.0;
        foreach (Variant wValue in chassis.wheels)
        {
            Tire w = wValue.As<Tire>();
            w.angle = route.spin / w.radius;
        }
        support.headlights(g.weather != 0);
        support.sync();
        SprayFrame air = new SprayFrame();
        for (int i = 0; i < 44; i++)
        {
            double age = Mathf.PosMod(i * .618 + t * .62, 1.0);
            double away = 1.7 + age * route.truck_speed * 1.46;
            Vector2 ground = route.tagging ? p - f * (float)away - tangent * 1.64f : route.along(route.truck_s - away);
            Vector2 away_dir = route.tagging ? tangent : route.heading(route.truck_s - away).Orthogonal();
            Vector2 shift = ground + away_dir * (float)(1.64 + (i % 2 != 0 ? .98 : -.98) + .3 * Math.Cos(i * .9));
            Vector3 pt = at(shift, .2 + age * (.58 + .42 * Math.Sin(i * .74))) + sand.air * .18f * (float)age;
            double w = .71 + 2.53 * age;
            air.add(pt, new Vector3((float)w, (float)w, 1.0f), new Color((float)Mathf.PosMod(.88 * i, 1.0), (float)Mathf.PosMod(.576 * i, 1.0), (float)age, (float)((1.0 - age) * .017 * route.truck_speed)));
        }
        air.draw(plume);
    }

    public void render_live(RideGame g, double dt)
    {
        double t = route.clock;
        double phase = route.rotor;
        servo.Rotation = servo.Rotation with { Z = (float)phase };
        counter.Rotation = counter.Rotation with { Z = (float)(phase * 2.0) };
        double amount = .195 * Math.Cos(phase * 2.0);
        pump.Position = pump.Position with { Y = (float)(sand.@base(23.0, 47.0) + amount) };
        textile.SetShaderParameter("gust", new Vector4(0.0f, 0.0f, (float)Math.Min(1.0, sand.air.Length() / 6.0), (float)t));
        bool started = route.mill_time >= 0.0;
        double flow = started ? Mathf.SmoothStep(.45, 1.23, t - route.mill_time) : 0.0;
        liquid.SetShaderParameter("phase", t);
        liquid.SetShaderParameter("pressure", flow);
        water.Visible = route.water > .001;
        water.Position = water.Position with { Y = (float)(sand.@base(23.78, 41.86) + .30 + route.water * .389) };
        jet.Visible = flow > .01;
        jet.Scale = new Vector3((float)flow, (float)(1.29 - .30 - route.water * .389), (float)flow) * (float)(.93 + .038 * Math.Cos(phase * 4.0));
        water_lamp.Emission = started ? new Color("89ffb2") : new Color("ff6419");
        water_lamp.EmissionEnergyMultiplier = (float)(started ? 2.01 : .88 + .61 * Math.Sin(4.0 * t));
        mine_parts.Visible = route.stage < 2;
        Vector3 c = at(CopperRun.STOPS[2].AsVector2());
        Vector3 a = c + new Vector3(-17.0f, 3.84f, -11.0f);
        Vector3 b = c + new Vector3(-6.5f, 6.34f, 0.0f);
        for (int i = 0; i < buckets.Count; i++)
        {
            MeshInstance3D bin = buckets[i].As<MeshInstance3D>();
            double u = Mathf.PosMod(i / 12.0 + t * .152, 1.0);
            bin.Position = a.Lerp(b, (float)u);
            bin.Rotation = new Vector3((float)(-.162 + Mathf.SmoothStep(.93, 1.0, u) * 1.47), .762f, 0.0f);
            bin.Scale = Vector3.One * (float)Math.Max(.001, Mathf.SmoothStep(0.0, .047, u) * (1.0 - Mathf.SmoothStep(.97, 1.0, u)));
        }
        truck(g);
    }

    public void playfield()
    {
        Vector2 p = FieldGames.ORIGIN;
        Vector3 @base = at(p);
        begin();
        for (int i = 0; i < 48; i++)
        {
            Vector2 d = Vector2.FromAngle((float)(Math.Tau * i / 48.0));
            Vector3 foot = at(p + d * (float)FieldGames.RADIUS) - @base;
            _pole(foot - Vector3.Up * .43f, foot + Vector3.Up * 3.96f, .07, PIPE);
            for (int j = 0; j < 2; j++)
            {
                Vector3 a = foot + Vector3.Up * (float)(3.9 - j * .67);
                Vector3 flag = new Vector3(-.72f, -.29f, 1.42f);
                _quad(a, a + flag, a + flag * .91f - Vector3.Up * .56f, a - Vector3.Up * .56f, j == 0 ? PAINT : CLOTH);
            }
            tube(foot, .21, .37, Brass, 12);
        }
        ring = finish(@base, enamel, 310.0);
        ring.Visible = false;
    }

    public void expedition(VehicleRig rig)
    {
        begin();
        // Loaded roof basket and tool cases on the long-travel truck.
        foreach (double x in new double[] { -.82, .82 })
        {
            foreach (double z in new double[] { -.69, .45 })
            {
                block(new Vector3((float)x, 2.081f, (float)z), new Vector3(.16f, .232f, .17f), PIPE);
            }
        }
        foreach (double h in new double[] { 2.18, 2.48 })
        {
            foreach (double x in new double[] { -.99, .99 })
            {
                _pole(new Vector3((float)x, (float)h, -.94f), new Vector3((float)x, (float)h, .58f), .034, OIL);
            }
            foreach (double z in new double[] { -.94, .58 })
            {
                _pole(new Vector3(-.99f, (float)h, (float)z), new Vector3(.99f, (float)h, (float)z), .034, OIL);
            }
        }
        for (int j = 0; j < 9; j++)
        {
            double x = -.96 + .24 * j;
            _pole(new Vector3((float)x, 2.18f, -.94f), new Vector3((float)x, 2.18f, .58f), .018, DesertCamp.IRON);
            foreach (double z in new double[] { -.94, .58 })
            {
                _pole(new Vector3((float)x, 2.18f, (float)z), new Vector3((float)x, 2.48f, (float)z), .015, TIN);
            }
        }
        for (int j = 0; j < 3; j++)
        {
            double x = -.59 + .59 * j;
            block(new Vector3((float)x, 2.39f, -.42f), new Vector3(.51f, .43f, .84f), j != 1 ? new Color("998055") : PAINT);
            block(new Vector3((float)x, 2.61f, -.42f), new Vector3(.54f, .064f, .86f), j == 1 ? Brass : new Color("b19b6b"));
            foreach (double d in new double[] { -.161, .161 })
            {
                block(new Vector3((float)(x + d), 2.424f, -.42f), new Vector3(.052f, .45f, .87f), OIL);
            }
        }
        for (int i = 0; i < 6; i++)
        {
            Vector3 a = new Vector3((float)(-.823 + i * .33), 2.31f, .588f);
            _pole(a - Vector3.Back * .116f, a + Vector3.Back * .077f, .124, OIL);
            _pole(a + Vector3.Back * .073f, a + Vector3.Back * .118f, .094, new GArray { 1, 2, 3, 4 }.Contains(i) ? CLOTH : Brass);
        }
        Vector3 whip = new Vector3(-1.0f, 2.13f, -.92f);
        _pole(whip, whip + Vector3.Up * 1.45f, .013, OIL);
        _quad(whip + Vector3.Up * 1.44f, whip + new Vector3(0, 1.31f, -.7f), whip + new Vector3(0, 1.16f, -.68f), whip + Vector3.Up * 1.19f, PAINT);
        MeshInstance3D box = finish(Vector3.Zero, enamel, 211.0);
        box.Reparent(rig.frame, false);
    }

    public void motocross()
    {
        Vector3 origin = at(BasinMx.START);
        begin();
        for (int i = 0; i < BasinMx.COUNT; i++)
        {
            Vector2 axis = BasinMx.tangent(i);
            Vector2 edge = axis.Orthogonal();
            foreach (double side in new double[] { -1.0, 1.0 })
            {
                Vector3 p = at(BasinMx.gate(i) + edge * (float)side * (float)BasinMx.WIDTH) - origin;
                Color shade = side > 0.0 ? PAINT : JADE;
                tube(p + Vector3.Up * .54f, .198, 1.4, shade, 10, .155);
                tube(p + Vector3.Up * 1.01f, .184, .18, CLOTH, 10);
                _pole(p + Vector3.Up, p + Vector3.Up * 3.23f, .052, PIPE);
                for (int j = 0; j < 2; j++)
                {
                    Vector3 a = p + Vector3.Up * (float)(3.2 - .49 * j);
                    Vector3 wind = new Vector3(-.48f, -.16f, .96f);
                    _quad(a, a + wind, a + wind * .89f - Vector3.Up * .43f, a - Vector3.Up * .43f, j == 0 ? shade : CLOTH);
                }
            }
        }
        // Alternating earth-coloured track blocks define both banked turns.
        foreach (double side in new double[] { -1.0, 1.0 })
        {
            for (int i = 0; i < 25; i++)
            {
                Vector2 u = Vector2.FromAngle((float)(Math.PI * i / 24.0)) * (float)side;
                foreach (double radius in new double[] { 29.0, 56.0 })
                {
                    Vector3 foot = at(BasinMx.CENTER + new Vector2(0.0f, (float)(80.0 * side)) + u * (float)radius) - origin;
                    Vector3 a = new Vector3(-u.Y, 0.0f, u.X);
                    for (int j = 0; j < 3; j++)
                    {
                        Vector3 center = foot + a * (j - 1) * .67f + Vector3.Up * .21f;
                        tube(center, .36, .68, i % 4 < 2 ? PAINT : CLOTH, 9, .34);
                    }
                }
            }
        }
        foreach (double side in new double[] { -1.0, 1.0 })
        {
            foreach (double x in new double[] { 11.3, 12.7 })
            {
                Vector3 a = new Vector3((float)(side * x), -1.0f, 0.0f);
                _pole(a, a + Vector3.Up * 9.0f, .13, PIPE);
            }
            for (int j = 0; j < 7; j++)
            {
                Vector3 a = new Vector3((float)(side * 11.3), j, 0.0f);
                _pole(a, a + new Vector3((float)(side * 1.4), 1, 0), .057, TIN);
                _pole(a + Vector3.Up, a + new Vector3((float)(side * 1.4), 0, 0), .054, PIPE);
            }
        }
        block(new Vector3(0.0f, 7.17f, 0.0f), new Vector3(26.0f, 1.91f, .62f), OIL);
        for (int row = 0; row < 2; row++)
        {
            for (int i = 0; i < 40; i++)
            {
                block(new Vector3((float)(i * .64 - 12.48), (float)(6.52 - row * .35), -.33f), new Vector3(.641f, .35f, .09f), (row + i) % 2 != 0 ? OIL : CLOTH);
            }
        }
        foreach (double side in new double[] { -1.0, 1.0 })
        {
            block(new Vector3((float)(9.71 * side), 7.52f, -.35f), new Vector3(6.54f, 1.13f, .2f), PAINT);
        }
        MeshInstance3D node = finish(origin, enamel, 487.0);
        type_on(node, "RED BASIN   /   MX", new Vector3(0.0f, 7.47f, -.37f), .89);
        board(BasinMx.START + new Vector2(-15.0f, -19.0f), .22, "RED BASIN", "2 LAPS    /    16 GATES", PAINT);
        paddock();
        // A separate ring bounds multiplayer tag within the main room area.
        Vector3 @base = at(BasinMx.TAG_CENTER);
        begin();
        for (int i = 0; i < 54; i++)
        {
            Vector3 f = at(BasinMx.TAG_CENTER + Vector2.FromAngle((float)(Math.Tau * i / 54.0)) * (float)BasinMx.TAG_RADIUS) - @base;
            _pole(f - Vector3.Up * .2f, f + Vector3.Up * 3.7f, .065, PIPE);
            for (int j = 0; j < 3; j++)
            {
                Vector3 a = f + Vector3.Up * (float)(3.65 - j * .57);
                Vector3 b = a + new Vector3(-.96f, -.23f, 1.43f);
                _quad(a, b, b - Vector3.Up * .51f, a - Vector3.Up * .51f, j != 1 ? PAINT : CLOTH);
            }
        }
        tag_flags = finish(@base, enamel, 318.0);
        tag_flags.Visible = false;
    }

    // A single infield batch. The shaded service bays face the start grid.
    // The open short side leaves a clear cut-through into the surrounding basin.
    public void paddock()
    {
        Vector2 point = BasinMx.START + new Vector2(-22.0f, 11.0f);
        Vector3 @base = at(point);
        begin();
        for (int j = 0; j < 3; j++)
        {
            Vector3 pit = at(point + new Vector2(-2.0f, (float)new GArray { -18.0, 14.0, 27.0 }[j].AsDouble())) - @base;
            Stand("tent", @base + pit, Math.PI, j == 1 ? JADE : PAINT);
            for (int i = 0; i < 3; i++)
            {
                drum(pit.X + 3.4 + i * .67, pit.Z + 4.58, pit.Y, i % 2 == 0 ? PAINT : PIPE);
            }
            crate(pit + new Vector3(1.95f, 0.0f, -1.23f));
            crate(pit + new Vector3(.88f, 0.0f, -1.38f));
            crate(pit + new Vector3(1.35f, .725f, -1.26f));
        }
        foreach (double side in new double[] { -1.0, 1.0 })
        {
            foreach (double end in new double[] { -1.0, 1.0 })
            {
                Vector3 leg = new Vector3((float)(2.2 * side), 0.0f, (float)(3.65 * end));
                _pole(leg - Vector3.Up * .7f, leg + Vector3.Up * 7.13f, .117, PIPE);
                _pole(leg, leg + new Vector3(0.0f, 4.22f, (float)(-7.3 * end)), .056, TIN);
                _pole(leg, leg + new Vector3((float)(-4.4 * side), 4.22f, 0.0f), .063, TIN);
            }
        }
        block(new Vector3(0.0f, 4.15f, 0.0f), new Vector3(5.0f, .43f, 7.9f), OIL);
        block(new Vector3(0.0f, 4.91f, 0.0f), new Vector3(4.66f, 1.32f, 7.57f), PAINT);
        block(new Vector3(0.0f, 6.12f, 0.0f), new Vector3(4.26f, 1.42f, 7.22f), new Color("253940"));
        block(new Vector3(0.0f, 6.97f, 0.0f), new Vector3(5.4f, .34f, 8.23f), CLOTH);
        for (int i = 0; i < 6; i++)
        {
            foreach (double side in new double[] { -1.0, 1.0 })
            {
                block(new Vector3((float)(2.19 * side), 6.05f, (float)(1.45 * i - 3.625)), new Vector3(.112f, 1.59f, .086f), TIN);
            }
        }
        for (int i = 0; i < 12; i++)
        {
            _pole(new Vector3(-.53f, (float)(4.35 + i * .31), 3.92f), new Vector3(.3f, (float)(4.35 + i * .31), 3.92f), .023, TIN);
        }
        foreach (double x in new double[] { -.53, .3 })
        {
            _pole(new Vector3((float)x, 4.21f, 3.92f), new Vector3((float)x, 7.8f, 3.92f), .046, TIN);
        }
        _pole(new Vector3(.45f, 7.0f, -.97f), new Vector3(.45f, 10.5f, -.97f), .065, PIPE);
        for (int i = 0; i < 3; i++)
        {
            _pole(new Vector3(-.23f, (float)(9.8 + i * .25), -.97f), new Vector3(1.15f, (float)(9.8 + i * .25), -.97f), .03, TIN);
        }
        for (int i = 0; i < 11; i++)
        {
            double z = i * 6.3 - 26.0;
            Vector3 a = at(point + new Vector2(7.0f, (float)z)) - @base;
            _pole(a - Vector3.Up * .34f, a + Vector3.Up * 1.13f, .057, PIPE);
            for (int k = 0; k < 2; k++)
            {
                block(a + new Vector3(0.0f, (float)(.52 + .38 * k), 3.14f), new Vector3(.087f, .198f, 6.31f), i % 2 != 0 ? CLOTH : PAINT);
            }
        }
        MeshInstance3D timing = finish(@base, enamel, 466.0);
        type_on(timing, "RED BASIN", new Vector3(0.0f, 4.91f, -3.82f), .45);
        type_on(timing, "TIMING", new Vector3(2.36f, 4.88f, 0.0f), .57, Math.PI / 2.0);
        sock(point + new Vector2(6.9f, -8.5f));
    }
}
