using Godot;
using Slipcrest.Runtime;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;

namespace Slipcrest.Rendering.Vehicles;

/// <summary>The strap between two machines as webbing with a shackle at each end.
/// The mesh is new in every frame, the arrays behind it are not.</summary>
public partial class TowLine : Node3D
{
    private const int Samples = 36;
    // How much of each end the reinforced sleeve covers.
    private const float Sleeve = .191f, Covered = .236f;
    private readonly Vector3[] _points = new Vector3[Samples + 1];
    private readonly Vector3[] _web = new Vector3[Samples + 3], _sides = new Vector3[Samples + 3], _normals = new Vector3[Samples + 3];
    private readonly Node3D[] _eyes = new Node3D[2];
    private readonly ImmediateMesh _ribbon = new();
    private StandardMaterial3D? _braid;

    public TowLine() => Visible = false;

    public int Faces => _ribbon.GetSurfaceCount();
    public Vector3 Eye(int end) => _eyes[end].GlobalPosition;

    /// <summary>Draws the strap where it hangs now. Pulling it is up to the ride.</summary>
    public void Sync(Tow tow)
    {
        if (!tow.attached || tow.First.disabled > 0 || tow.Second.disabled > 0)
        {
            Visible = false;
            return;
        }
        Prepare();
        var (start, end) = tow.Ends();
        var across = Vector3.Up.Cross(end - start).Normalized();
        if (across.IsZeroApprox()) across = Vector3.Right;
        tow.strap.Ribbon(tow.First.sand.soil, start, end, across, _points);
        Position = start;
        Visible = true;
        Shackle(0, _points[0], _points[2], across);
        Shackle(1, _points[Samples], _points[Samples - 2], across);
        // Terminate the cut ends inside the reinforced sleeves. Avoid drawing
        // the webbing through the holes in the two shackles.
        int first = 1, last = Samples - 1, count = 0;
        while (first < Samples - 2 && _points[first].DistanceTo(_points[0]) < Covered) first++;
        while (last > first && _points[last].DistanceTo(_points[Samples]) < Covered) last--;
        _web[count++] = _eyes[0].Position + _eyes[0].Basis.Z * Sleeve;
        for (int i = first; i <= last; i++) _web[count++] = _points[i];
        _web[count++] = _eyes[1].Position + _eyes[1].Basis.Z * Sleeve;
        Weave(count, across, tow.resting);
    }

    /// <summary>A short piece, so that everything about it has been drawn once.</summary>
    public void Sample(Vector3 at)
    {
        Prepare();
        Position = at;
        (_web[0], _web[1]) = (Vector3.Zero, Vector3.Back);
        Weave(2, Vector3.Right, 1);
        Visible = true;
    }

    private void Shackle(int end, Vector3 at, Vector3 next, Vector3 across)
    {
        var along = Along(at, next);
        var side = Side(across, along);
        _eyes[end].Transform = new(new Basis(side, along.Cross(side), along), at);
    }

    private static Vector3 Along(Vector3 from, Vector3 to)
    {
        var along = from.DirectionTo(to);
        return along.LengthSquared() < .5f ? Vector3.Back : along;
    }

    private static Vector3 Side(Vector3 across, Vector3 along)
    {
        var side = across.Slide(along).Normalized();
        return side.IsZeroApprox() ? along.Cross(Vector3.Up).Normalized() : side;
    }

    // A narrow solid cross-section keeps an edge visible even in profile.
    private void Weave(int count, Vector3 across, double length)
    {
        for (int i = 0; i < count; i++)
        {
            var along = Along(_web[Math.Max(0, i - 1)], _web[Math.Min(count - 1, i + 1)]);
            double f = i / (count - 1.0);
            double roll = (.56 + .22 * Math.Sin(f * 6.7)) * Mathf.SmoothStep(0.0, .14, Math.Min(f, 1 - f));
            _sides[i] = Side(across, along).Rotated(along, (float)roll);
            _normals[i] = along.Cross(_sides[i]);
        }
        _ribbon.ClearSurfaces();
        for (int face = 0; face < 4; face++)
        {
            bool flat = face < 2;
            float s = face % 2 == 0 ? 1 : -1, extent = flat ? .008f : .052f;
            _ribbon.SurfaceBegin(Mesh.PrimitiveType.TriangleStrip, _braid);
            for (int i = 0; i < count; i++)
            {
                float v = (float)(i / (count - 1.0) * length * 1.74);
                var normal = (flat ? _normals[i] : _sides[i]) * s;
                var width = (flat ? _sides[i] * .052f : _normals[i] * .008f) * s;
                for (int edge = 0; edge < 2; edge++)
                {
                    _ribbon.SurfaceSetNormal(normal);
                    _ribbon.SurfaceSetUV(new(flat ? edge : .02f, v));
                    _ribbon.SurfaceAddVertex(_web[i] + normal * extent + width * (edge * 2 - 1));
                }
            }
            _ribbon.SurfaceEnd();
        }
    }

    private static StandardMaterial3D Metal(string colour, float gloss) => new()
    {
        AlbedoColor = new Color(colour), Metallic = gloss, Roughness = .31f
    };

    private static void Fit(Node3D parent, Mesh shape, Material finish, float z, float angle, Vector3 scale) =>
        parent.AddChild(new MeshInstance3D
        {
            Mesh = shape, MaterialOverride = finish, Position = new(0, 0, z), Rotation = new(0, 0, angle), Scale = scale
        });

    private void Prepare()
    {
        if (_braid != null) return;
        var steel = Metal("bbc6d0", .86f);
        var hook = Metal("e84115", .53f);
        var rubber = Metal("22252a", .1f);
        var collar = Metal("ffbe18", .12f);
        var link = new TorusMesh { InnerRadius = .034f, OuterRadius = .061f, Rings = 24, RingSegments = 10 };
        var pin = new CylinderMesh { TopRadius = .022f, BottomRadius = .022f, Height = .168f, RadialSegments = 8 };
        var eye = new TorusMesh { InnerRadius = .028f, OuterRadius = .047f, Rings = 24, RingSegments = 8 };
        var ferrule = new BoxMesh { Size = new(.106f, .055f, .135f) };
        for (int i = 0; i < 2; i++)
        {
            var mount = _eyes[i] = new Node3D();
            AddChild(mount);
            // A red bow shackle crosses a pinned steel bolt. The eye of the
            // webbing interlocks at right angles, inside a black chafe sleeve.
            Fit(mount, link, hook, .054f, Mathf.Pi / 2, new(1, 1, 1.37f));
            Fit(mount, pin, steel, 0, Mathf.Pi / 2, Vector3.One);
            Fit(mount, eye, collar, .123f, 0, new(1, 1.36f, 1.53f));
            Fit(mount, ferrule, rubber, .215f, 0, Vector3.One);
            Fit(mount, ferrule, collar, .189f, 0, new(1.02f, 1.04f, .086f));
            Fit(mount, ferrule, collar, .245f, 0, new(1.02f, 1.04f, .086f));
        }
        AddChild(new MeshInstance3D { Mesh = _ribbon });
        _braid = new StandardMaterial3D
        {
            CullMode = BaseMaterial3D.CullModeEnum.Disabled, Roughness = .78f, AlbedoTexture = Webbing(),
            TextureFilter = BaseMaterial3D.TextureFilterEnum.LinearWithMipmapsAnisotropic
        };
    }

    private static ImageTexture Webbing()
    {
        Color orange = new("ffb013"), hem = new("3c221a"), edging = new("fc5b0b"), stitch = new("ffefbd"), mark = new("362421");
        var weave = Image.CreateEmpty(48, 192, true, Image.Format.Rgb8);
        for (int y = 0; y < 192; y++)
            for (int x = 0; x < 48; x++)
            {
                int edge = Math.Min(x, 47 - x);
                var tint = edge < 2 ? hem : edge < 5 ? edging : edge < 7 && y % 9 < 6 ? stitch
                    : (y + Math.Abs(24 - x)) % 192 < 19 ? mark : orange;
                float thread = (y + x * 2) % 5 < 3 ? 1 : .78f;
                weave.SetPixel(x, y, new(tint.R * thread, tint.G * thread, tint.B * thread));
            }
        weave.GenerateMipmaps();
        return ImageTexture.CreateFromImage(weave);
    }
}
