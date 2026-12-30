using Godot;

namespace Slipcrest.World;

/// <summary>What is worth riding to. Every landmark stands at an anchor on the
/// map and takes its height from the ground when it loads. The models come from
/// tools/landmarks.</summary>
public partial class Landmarks : Node3D
{
    internal readonly record struct Site(string Model, Vector2 At, float Yaw);

    internal static readonly Site[] Sites =
    [
        new("calloway", new(2396, 380), .16f),
        new("lugger", new(2276, -720), 2.1f),
        new("lantern", new(2560, -2640), 2.5f)
    ];

    private static readonly Lazy<Texture2D> Grain = new(() => GD.Load<Texture2D>("res://assets/sand/grain.jpg"));
    private static readonly Lazy<ShaderMaterial> Relic = new(() =>
    {
        var relic = Paint("relic");
        relic.SetShaderParameter("scans", GD.Load<CompressedTexture2DArray>("res://assets/landmarks/scans.webp"));
        relic.SetShaderParameter("form", GD.Load<CompressedTexture2DArray>("res://assets/landmarks/form.webp"));
        return relic;
    });
    private static readonly Dictionary<LandmarkModel.Look, Lazy<ShaderMaterial>> Paints = new()
    {
        [LandmarkModel.Look.Solid] = Relic,
        [LandmarkModel.Look.Soft] = new(() => Paint("relic_drift")),
        [LandmarkModel.Look.Beam] = new(() => Paint("relic_beam"))
    };

    // Parts that turn about the mark that carries their name, in radians per second.
    private static readonly Dictionary<string, float> Rates = new() { ["lens"] = .42f, ["beam"] = .42f };
    private readonly List<(Node3D Node, Vector3 Axis, float Rate)> _turning = [];
    // What only shows after dark.
    private readonly List<Node3D> _night = [];
    private readonly List<SpotLight3D> _lamps = [];
    private float _dusk = -1;

    // Plates are thin, so both of their sides cast.
    private static readonly Lazy<StandardMaterial3D> Dark = new(() => new() { CullMode = BaseMaterial3D.CullModeEnum.Disabled });

    private static ShaderMaterial Paint(string shader)
    {
        var paint = new ShaderMaterial { Shader = GD.Load<Shader>($"res://shaders/{shader}.gdshader") };
        paint.SetShaderParameter("grain", Grain.Value);
        return paint;
    }

    /// <summary>Stand every landmark on the ground.</summary>
    internal void Raise(Func<double, double, double> ground, Func<double, double, Color> soil)
    {
        foreach (var site in Sites) Raise(site, new LandmarkModel(site.Model), ground, soil);
    }

    /// <summary>Banks of loose ground take the linear colour of the soil they lie on.</summary>
    internal void Raise(Site site, LandmarkModel model, Func<double, double, double> ground, Func<double, double, Color> soil)
    {
        var anchor = Pose(site.At, site.Yaw, ground);
        var root = new Node3D { Name = site.Model, Transform = anchor };
        AddChild(root);
        var placed = model.Places.ToLookup(place => place.Part);
        foreach (var part in model.Parts.Values)
        {
            var laid = part;
            if (part.Seat == LandmarkModel.Seat.Draped) laid = laid with { Points = Drape(part.Points, anchor, ground) };
            if (part.Look == LandmarkModel.Look.Soft) laid = laid with { Shade = Match(part, anchor, soil) };
            var mesh = LandmarkModel.Mesh(laid);
            var shadow = part.Look == LandmarkModel.Look.Solid ? LandmarkModel.Shadow(laid) : null;
            if (!placed.Contains(part.Name)) Hang(root, part, mesh, shadow, Transform3D.Identity);
            if (model.Marks.TryGetValue(part.Name, out var hub)) Turn((Node3D)root.GetChild(-1), part, hub);
            foreach (var place in placed[part.Name]) Hang(root, part, mesh, shadow, anchor.AffineInverse() * Stand(place, anchor, ground));
        }
    }

    private void Turn(Node3D node, LandmarkModel.Part part, (Vector3 At, Vector3 Toward) hub)
    {
        node.Position = hub.At;
        _turning.Add((node, hub.Toward, Rates[part.Name]));
        if (part.Look != LandmarkModel.Look.Beam) return;
        _night.Add(node);
        // The beam also sweeps over the ground.
        foreach (float side in (ReadOnlySpan<float>)[0, Mathf.Pi])
        {
            var lamp = new SpotLight3D
            {
                Rotation = new(-.03f, side, 0), SpotRange = 420, SpotAngle = 3.2f, SpotAttenuation = .4f, LightEnergy = 26,
                LightColor = new Color(1, .87f, .64f), LightSpecular = .2f,
                DistanceFadeEnabled = true, DistanceFadeBegin = 500, DistanceFadeLength = 120
            };
            node.AddChild(lamp);
            _lamps.Add(lamp);
        }
    }

    /// <summary>Turn what turns and light the lamps. The angle follows from the
    /// clock of the ride alone, so every rider sees the same beam.</summary>
    internal void Animate(double clock, float dusk)
    {
        foreach (var (node, axis, rate) in _turning) node.Basis = new(axis, (float)(clock * rate % Math.Tau));
        if (dusk == _dusk) return;
        _dusk = dusk;
        foreach (var paint in Paints.Values)
            if (paint.IsValueCreated) paint.Value.SetShaderParameter("dusk", dusk);
        foreach (var node in _night) node.Visible = dusk > .02f;
        // A pool of light on ground that the sun still reaches would cost its price for nothing.
        foreach (var lamp in _lamps)
        {
            lamp.Visible = dusk > .4f;
            lamp.LightEnergy = 26 * dusk;
        }
    }

    // Shadows fall beyond a hundred metres only from the baked light.
    private static void Hang(Node3D root, LandmarkModel.Part part, Mesh mesh, Mesh? shadow, Transform3D pose)
    {
        var item = new MeshInstance3D
        {
            Name = part.Name,
            Mesh = mesh,
            Transform = pose,
            MaterialOverride = Paints[part.Look].Value,
            VisibilityRangeBegin = part.Begin,
            VisibilityRangeEnd = part.Range,
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off
        };
        root.AddChild(item);
        if (shadow != null && part.Begin < 60)
            item.AddChild(new MeshInstance3D
            {
                Mesh = shadow, MaterialOverride = Dark.Value, CastShadow = GeometryInstance3D.ShadowCastingSetting.ShadowsOnly,
                VisibilityRangeEnd = part.Range > 0 ? Math.Min(part.Range, 160) : 160
            });
    }

    private static Transform3D Pose(Vector2 at, float yaw, Func<double, double, double> ground) =>
        new(new Basis(Vector3.Up, yaw), new((float)at.X, (float)ground(at.X, at.Y), (float)at.Y));

    /// <summary>A loose piece on the ground, which leans with part of its slope.</summary>
    internal static Transform3D Stand(LandmarkModel.Place place, Transform3D anchor, Func<double, double, double> ground)
    {
        var p = anchor * new Vector3(place.At.X, 0, place.At.Y);
        const double d = 1;
        var up = new Vector3((float)(ground(p.X - d, p.Z) - ground(p.X + d, p.Z)) * place.Lean, (float)(2 * d),
            (float)(ground(p.X, p.Z - d) - ground(p.X, p.Z + d)) * place.Lean).Normalized();
        var turn = new Basis(new Quaternion(Vector3.Up, up)) * anchor.Basis * new Basis(Vector3.Up, place.Yaw);
        return new(turn.Scaled(Vector3.One * place.Scale), new(p.X, (float)ground(p.X, p.Z) + place.Rise, p.Z));
    }

    private static Color[] Match(LandmarkModel.Part part, Transform3D anchor, Func<double, double, Color> soil) =>
        [.. part.Points.Zip(part.Shade, (point, shade) =>
        {
            var p = anchor * point;
            return soil(p.X, p.Z) with { A = shade.A };
        })];

    /// <summary>Lift each vertex by the ground below it.</summary>
    private static Vector3[] Drape(Vector3[] points, Transform3D anchor, Func<double, double, double> ground)
    {
        var laid = new Vector3[points.Length];
        for (int i = 0; i < points.Length; i++)
        {
            var p = anchor * points[i];
            laid[i] = points[i] with { Y = points[i].Y + (float)ground(p.X, p.Z) - anchor.Origin.Y };
        }
        return laid;
    }
}
