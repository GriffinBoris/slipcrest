#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class Tow : Node3D
{
    public const double MAX_DISTANCE = 9.144;
    public const double MAX_SPEED = 1.34112;
    public const double MAX_FORCE = 8200.0;
    public const int SAMPLES = 36;
    public static readonly GArray TIE_FRONT = new GArray
    {
        new Vector3(0.0f, 1.022f, .515f),
        new Vector3(0.0f, .521f, 1.104f),
        new Vector3(0.0f, .517f, 1.485f),
        new Vector3(0.0f, .565f, .922f),
        new Vector3(0, .534f, 1.683f),
        new Vector3(0, .638f, 2.336f)
    };
    public static readonly GArray TIE_BACK = new GArray
    {
        new Vector3(0.0f, .946f, -.924f),
        new Vector3(0.0f, .504f, -1.014f),
        new Vector3(0.0f, .399f, -1.525f),
        new Vector3(0.0f, .672f, -1.019f),
        new Vector3(0, .49f, -1.685f),
        new Vector3(0, .561f, -2.346f)
    };
    public static readonly GArray TIE_SIDE = new GArray
    {
        new Vector3(.157f, .608f, .227f),
        new Vector3(.436f, .287f, .081f),
        new Vector3(.415f, .79f, .108f),
        new Vector3(.444f, .264f, .06f),
        new Vector3(.857f, .426f, .15f),
        new Vector3(1.049f, .55f, .21f)
    };
    public bool attached = false;
    public RecoveryStrap strap = new RecoveryStrap();
    public string reason = "";
    public double span
    {
        get => strap.Span;
    }
    public double pull
    {
        get => strap.Pull;
        set => strap.Pull = value;
    }
    public double resting
    {
        get => strap.Resting;
        set => strap.Resting = value;
    }
    public double tension
    {
        get => strap.Tension;
        set => strap.Tension = value;
    }
    public bool winding
    {
        get => strap.Winding;
        set => strap.Winding = value;
    }
    public GArray pair = new GArray();
    public GArray pins = new GArray { Vector3.Zero, Vector3.Zero };
    public GArray eyes = new GArray();
    public ImmediateMesh ribbon;
    public StandardMaterial3D braid;

    public Tow()
    {
        Visible = false;
    }

    public void release()
    {
        foreach (Variant mValue in pair)
        {
            Machine m = mValue.As<Machine>();
            m.tow_load = 0.0;
        }
        pair.Clear();
        Visible = false;
        attached = false;
        strap.Release();
        reason = "";
    }

    public override void _ExitTree()
    {
        release();
    }

    public void _unhook(string message)
    {
        release();
        reason = message;
    }

    public Vector3 _tie(Machine m, Vector3 toward)
    {
        // Keep the chosen tie fixed to the chassis even when turning round.
        Vector3 local = m.basis.Transposed() * toward;
        Vector3 pin = local.Z > 0.0 ? TIE_FRONT[m.kind].AsVector3() : TIE_BACK[m.kind].AsVector3();
        if (Math.Abs(local.X) > 1.55 * Math.Abs(local.Z))
        {
            pin = TIE_SIDE[m.kind].AsVector3();
            pin.X *= (float)Math.Sign(local.X);
        }
        return pin - Vector3.Up * (float)m.com;
    }

    public string toggle(GArray riders, int requesting_index)
    {
        if (attached)
        {
            release();
            return "Tow strap released";
        }
        if (riders.Count != 2 || !new GArray { 0, 1 }.Contains(requesting_index))
        {
            return "Tow requires two riders";
        }
        Machine a = riders[0].As<Machine>();
        Machine b = riders[1].As<Machine>();
        Vector3 line = b.p - a.p;
        if (a.disabled > 0.0 || b.disabled > 0.0)
        {
            return "Recover both vehicles first";
        }
        if (!a.grounded || !b.grounded || Math.Min(a.basis.Y.Y, b.basis.Y.Y) < .53)
        {
            return "Land both vehicles to attach";
        }
        if (line.Length() > MAX_DISTANCE)
        {
            return "Move within 30 ft to attach";
        }
        if (Math.Max(a.v.Length(), b.v.Length()) > MAX_SPEED)
        {
            return "Slow both vehicles below 3 mph";
        }
        pins[0] = _tie(a, line);
        pins[1] = _tie(b, -line);
        Vector3 start = a.p + a.basis * pins[0].AsVector3();
        Vector3 end = b.p + b.basis * pins[1].AsVector3();
        if (start.DistanceTo(end) < .52 || line.Dot(end - start) <= 0.0)
        {
            return "Leave a little space between vehicles";
        }
        strap.Route(a.sand.soil, start, end);
        // Pay out enough webbing for this gap, with a small run-up before it loads.
        resting = span + Math.Clamp(span * .091, .21, .48);
        pair = riders.Duplicate();
        attached = true;
        reason = "";
        return "Tow strap attached  •  Ease onto the throttle";
    }

    public bool _valid(GArray riders)
    {
        if (!attached)
        {
            return false;
        }
        if (riders.Count != 2 || pair[0].As<Machine>() != riders[0].As<Machine>() || pair[1].As<Machine>() != riders[1].As<Machine>())
        {
            release();
            return false;
        }
        if (pair[0].As<Machine>().disabled > 0.0 || pair[1].As<Machine>().disabled > 0.0)
        {
            _unhook("Tow strap released after crash");
            return false;
        }
        return true;
    }

    public void step(GArray riders, double dt)
    {
        if (!_valid(riders) || dt <= 0.0)
        {
            return;
        }
        Machine a = pair[0].As<Machine>();
        Machine b = pair[1].As<Machine>();
        var strapResult = strap.Step(a.sand.soil, a.physics, b.physics, pins[0].AsVector3(), pins[1].AsVector3(), dt, MAX_FORCE);
        if (strapResult == 1)
        {
            _unhook("Tow strap snapped  •  Reconnect at rest");
        }
        else if (strapResult == 2)
        {
            _unhook("Tow strap snapped  •  Pull more gently");
        }
    }

    public StandardMaterial3D _metal(string colour, double gloss)
    {
        StandardMaterial3D mat = new StandardMaterial3D();
        mat.AlbedoColor = new Color(colour);
        mat.Metallic = (float)gloss;
        mat.Roughness = .31f;
        return mat;
    }

    public void _fit(Node3D parent, Mesh shape, Material mat, double z, double angle, Vector3 scale3)
    {
        MeshInstance3D part = new MeshInstance3D();
        part.Mesh = shape;
        part.MaterialOverride = mat;
        parent.AddChild(part);
        part.Rotation = part.Rotation with { Z = (float)angle };
        part.Position = part.Position with { Z = (float)z };
        part.Scale = scale3;
    }

    public void _make_gear()
    {
        StandardMaterial3D steel = _metal("bbc6d0", .86);
        StandardMaterial3D hook = _metal("e84115", .53);
        StandardMaterial3D rubber = _metal("22252a", .1);
        StandardMaterial3D collar = _metal("ffbe18", .12);
        TorusMesh link = new TorusMesh();
        link.InnerRadius = .034f;
        link.OuterRadius = .061f;
        link.Rings = 24;
        link.RingSegments = 10;
        CylinderMesh pin = new CylinderMesh();
        pin.TopRadius = .022f;
        pin.BottomRadius = .022f;
        pin.Height = .168f;
        pin.RadialSegments = 8;
        TorusMesh eye = new TorusMesh();
        eye.InnerRadius = .028f;
        eye.OuterRadius = .047f;
        eye.Rings = 24;
        eye.RingSegments = 8;
        BoxMesh ferrule = new BoxMesh();
        ferrule.Size = new Vector3(.106f, .055f, .135f);
        for (int i = 0; i < 2; i++)
        {
            Node3D mount = new Node3D();
            AddChild(mount);
            eyes.Add(mount);
            // A red bow shackle crosses a pinned steel bolt. The eye of the
            // webbing interlocks at right angles, inside a black chafe sleeve.
            _fit(mount, link, hook, .054, Math.PI / 2.0, new Vector3(1.0f, 1.0f, 1.37f));
            _fit(mount, pin, steel, 0.0, Math.PI / 2.0, Vector3.One);
            _fit(mount, eye, collar, .123, 0.0, new Vector3(1.0f, 1.36f, 1.53f));
            _fit(mount, ferrule, rubber, .215, 0.0, Vector3.One);
            foreach (double z in new double[] { .189, .245 })
            {
                _fit(mount, ferrule, collar, z, 0.0, new Vector3(1.02f, 1.04f, .086f));
            }
        }
        ribbon = new ImmediateMesh();
        MeshInstance3D mesh_node = new MeshInstance3D();
        mesh_node.Mesh = ribbon;
        AddChild(mesh_node);
        braid = new StandardMaterial3D();
        braid.CullMode = BaseMaterial3D.CullModeEnum.Disabled;
        braid.Roughness = .78f;
        Image weave = Image.CreateEmpty(48, 192, true, Image.Format.Rgb8);
        for (int y = 0; y < 192; y++)
        {
            for (int x = 0; x < 48; x++)
            {
                int edge = Math.Min(x, 47 - x);
                Color tint = new Color("ffb013");
                if (edge < 5)
                {
                    tint = edge < 2 ? new Color("3c221a") : new Color("fc5b0b");
                }
                else if (edge < 7 && y % 9 < 6)
                {
                    tint = new Color("ffefbd");
                }
                else if ((y + Math.Abs(24 - x)) % 192 < 19)
                {
                    tint = new Color("362421");
                }
                double thread = (y + x * 2) % 5 < 3 ? 1.0 : .78;
                weave.SetPixel(x, y, new Color((float)(tint.R * thread), (float)(tint.G * thread), (float)(tint.B * thread)));
            }
        }
        weave.GenerateMipmaps();
        braid.AlbedoTexture = ImageTexture.CreateFromImage(weave);
        braid.TextureFilter = BaseMaterial3D.TextureFilterEnum.LinearWithMipmapsAnisotropic;
    }

    public void sync(GArray riders)
    {
        // Render callbacks never release the line. The next fixed tick will emit
        // the crash reason so a split-screen render cannot consume a notification.
        if (!attached || !riders.RecursiveEqual(pair) || pair[0].As<Machine>().disabled > 0.0 || pair[1].As<Machine>().disabled > 0.0)
        {
            Visible = false;
            return;
        }
        if (ribbon == null)
        {
            _make_gear();
        }
        Machine a = pair[0].As<Machine>();
        Machine b = pair[1].As<Machine>();
        Vector3 start = a.p + a.basis * pins[0].AsVector3();
        Vector3 end = b.p + b.basis * pins[1].AsVector3();
        Vector3 across = Vector3.Up.Cross(end - start).Normalized();
        if (across.IsZeroApprox())
        {
            across = Vector3.Right;
        }
        Vector3[] points = strap.Ribbon(a.sand.soil, start, end, across, SAMPLES);
        Position = start;
        Visible = true;
        for (int i = 0; i < 2; i++)
        {
            int k = i == 0 ? 0 : SAMPLES;
            Vector3 dir = points[k].DirectionTo(points[i == 0 ? 2 : SAMPLES - 2]);
            if (dir.LengthSquared() < .5)
            {
                dir = Vector3.Back;
            }
            Vector3 side = across.Slide(dir).Normalized();
            if (side.IsZeroApprox())
            {
                side = dir.Cross(Vector3.Up).Normalized();
            }
            eyes[i].As<Node3D>().Transform = new Transform3D(new Basis(side, dir.Cross(side), dir), points[k]);
        }
        // Terminate the cut ends inside the reinforced sleeves. Avoid drawing
        // the webbing through the holes in the two shackles.
        int first = 1;
        int last = SAMPLES - 1;
        while (first < SAMPLES - 2 && points[first].DistanceTo(points[0]) < .236)
        {
            first += 1;
        }
        while (last > first && points[last].DistanceTo(points[SAMPLES]) < .236)
        {
            last -= 1;
        }
        Vector3[] web = Array.Empty<Vector3>();
        Append(ref web, eyes[0].As<Node3D>().Position + eyes[0].As<Node3D>().Basis.Z * .191f);
        for (int i = first; i < last + 1; i++)
        {
            Append(ref web, points[i]);
        }
        Append(ref web, eyes[1].As<Node3D>().Position + eyes[1].As<Node3D>().Basis.Z * .191f);
        _draw_belt(web, across);
    }

    public void _draw_belt(Vector3[] points, Vector3 across)
    {
        // A narrow solid cross-section keeps an edge visible even in profile.
        Vector3[] sides = Array.Empty<Vector3>();
        Vector3[] normals = Array.Empty<Vector3>();
        int n = points.Length;
        for (int i = 0; i < n; i++)
        {
            Vector3 dir = points[Math.Max(0, i - 1)].DirectionTo(points[Math.Min(n - 1, i + 1)]);
            if (dir.LengthSquared() < .5)
            {
                dir = Vector3.Back;
            }
            Vector3 side = across.Slide(dir).Normalized();
            if (side.IsZeroApprox())
            {
                side = dir.Cross(Vector3.Up).Normalized();
            }
            double f = i / (n - 1.0);
            double roll = (.56 + .22 * Math.Sin(f * 6.7)) * Mathf.SmoothStep(0.0, .14, Math.Min(f, 1.0 - f));
            side = side.Rotated(dir, (float)roll);
            Append(ref sides, side);
            Append(ref normals, dir.Cross(side));
        }
        ribbon.ClearSurfaces();
        for (int face = 0; face < 4; face++)
        {
            ribbon.SurfaceBegin(Mesh.PrimitiveType.TriangleStrip, braid);
            double s = face % 2 == 0 ? 1.0 : -1.0;
            for (int i = 0; i < n; i++)
            {
                double y = i / (n - 1.0) * resting * 1.74;
                Vector3 normal = face < 2 ? normals[i] : sides[i];
                Vector3 width = face < 2 ? sides[i] * .052f : normals[i] * .008f;
                double extent = face < 2 ? .008 : .052;
                for (int edge = 0; edge < 2; edge++)
                {
                    ribbon.SurfaceSetNormal(normal * (float)s);
                    ribbon.SurfaceSetUV(new Vector2((float)(face < 2 ? edge : .02), (float)y));
                    ribbon.SurfaceAddVertex(points[i] + normal * (float)s * (float)extent + width * (float)s * (edge * 2 - 1));
                }
            }
            ribbon.SurfaceEnd();
        }
    }
}
