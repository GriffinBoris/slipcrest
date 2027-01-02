using Godot;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.World;

/// <summary>What is worth riding to. Every landmark stands at an anchor on the
/// map and takes its height from the ground when it loads. The models come from
/// tools/landmarks.</summary>
public partial class Landmarks : Node3D
{
    /// <summary>Clear is the radius in which nothing loose may lie.</summary>
    internal readonly record struct Site(string Model, Vector2 At, float Yaw, float Clear = 0);

    internal static readonly Site[] Sites =
    [
        new("calloway", new(2980, 380), .17f),
        new("lugger", new(2764, -720), 2.27f),
        new("lantern", new(2560, -2640), 2.5f),
        new("battery", new(-2230, -935), .97f, 22),
        new("lava", new(-898, -136), .95f, 16),
        new("kite", new(60, 670), .35f, 55),
        new("screen", new(-168, 420), 0, 20),
        new("quarry", new(-484, 622), 0),
        new("saltworks", new(-1400, 2070), .12f, 75),
        new("stacks", new(-2296, 1588), 0, 5),
        new("arch", new(133, 1627), .46f),
        new("whale", new(2746, 1120), 1.28f),
        new("tamarind", new(1500, 1230), -.291f, 95),
        new("mine", new(-924, 1193), -.25f, 70),
        new("plane", new(-1013, -1109), -2.094f)
    ];

    /// <summary>It lies in the middle of the sea stacks.</summary>
    internal static readonly Vector2 Blowhole = Array.Find(Sites, site => site.Model == "stacks").At;

    /// <summary>Every wave of the swell pushes water up its shaft, one harder than the other:
    /// which wave it is, its age in seconds and its force up to 1.</summary>
    internal static (double Wave, double Age, double Force) Blast(double clock)
    {
        const double period = 9.5;
        double wave = Math.Floor(clock / period), push = Math.Sin(wave * 2.4) * .5 + Math.Sin(wave * .77 + 1) * .5;
        return (wave, clock - wave * period, Math.Clamp(.62 + .45 * push, .22, 1));
    }

    private static readonly Lazy<Texture2D> Grain = new(() => GD.Load<Texture2D>("res://assets/sand/grain.jpg"));
    private static readonly Lazy<ShaderMaterial> Solid = new(() =>
    {
        var relic = Paint("relic");
        relic.SetShaderParameter("scans", GD.Load<CompressedTexture2DArray>("res://assets/landmarks/scans.webp"));
        relic.SetShaderParameter("form", GD.Load<CompressedTexture2DArray>("res://assets/landmarks/form.webp"));
        return relic;
    });
    private static readonly Dictionary<LandmarkModel.Look, Lazy<ShaderMaterial>> Paints = new()
    {
        [LandmarkModel.Look.Soft] = new(() => Paint("relic_drift")),
        [LandmarkModel.Look.Beam] = new(() => Paint("relic_beam")),
        [LandmarkModel.Look.Rock] = new(() =>
        {
            var rock = Paint("arch");
            Runtime.GroundMaterial.Rock(rock);
            rock.SetShaderParameter("sand_table", Runtime.GroundMesh.sand_table ??= SandDetail.CreateTable());
            return rock;
        })
    };

    // Parts that turn about the mark that carries their name, in radians per second.
    private static readonly Dictionary<string, float> Rates = new() { ["lens"] = .42f, ["beam"] = .42f, ["rotor"] = 1.15f };
    private readonly List<(Node3D Node, Transform3D Still, Vector3 Axis, float Rate)> _turning = [];
    // What only shows after dark.
    private readonly List<Node3D> _night = [];
    private readonly List<SpotLight3D> _lamps = [];
    // What the landmarks over a tunnel wear. Each knows its own openings.
    private readonly List<ShaderMaterial> _open = [];
    internal readonly List<Passage> Passages = [];
    internal readonly LandmarkSolids Solids = new();
    private float _dusk = -1;

    // Plates are thin, so both of their sides cast.
    private static readonly Lazy<StandardMaterial3D> Dark = new(() => new() { CullMode = BaseMaterial3D.CullModeEnum.Disabled });

    private static ShaderMaterial Paint(string shader)
    {
        var paint = new ShaderMaterial { Shader = GD.Load<Shader>($"res://shaders/{shader}.gdshader") };
        if (shader is "relic" or "relic_drift") paint.SetShaderParameter("grain", Grain.Value);
        if (shader is "relic_drift") paint.SetShaderParameter("estuary_map", Runtime.GroundMaterial.COAST);
        return paint;
    }

    /// <summary>The linear colour of the bare ground.</summary>
    internal static Color Soil(double x, double z) => Island.Tint(x, z).SrgbToLinear();

    internal Strewn? Strewn { get; private set; }

    /// <summary>Spread the loose pieces of the whole island as the ride knows them.</summary>
    internal void Strew()
    {
        AddChild(Strewn = new() { Name = "strewn" });
        Strewn.Raise(Groundwork.Pieces.Model, Groundwork.Pieces.Fragments, Groundwork.Pieces.Pieces);
    }

    /// <summary>Spread the loose pieces of an area once the landmarks in it stand.</summary>
    internal Strewn Strew(Rect2 area, Func<double, double, double> ground, Func<double, double, Strewn.Land> land)
    {
        var strewn = new Strewn { Name = "strewn" };
        AddChild(strewn);
        strewn.Raise(area, ground, land, Taken, Solids);
        Solids.Settle();
        return strewn;

        bool Taken(double x, double z, float reach) => Landmarks.Taken(x, z, reach, Passages, Solids, ground);
    }

    /// <summary>Whether the ground is cut away or built over.</summary>
    internal static bool Covered(double x, double z, float reach, IEnumerable<Passage> passages, LandmarkSolids solids, Func<double, double, double> ground)
    {
        foreach (var passage in passages)
            foreach (var hole in passage.Holes)
                if (hole.Edge(x, z) < reach + 1) return true;
        return solids.Near(new((float)x, (float)ground(x, z), (float)z), reach);
    }

    // How far the ground before a mouth stays free.
    private const float Approach = 13;

    /// <summary>Whether a landmark leaves no room here for anything else.</summary>
    internal static bool Taken(double x, double z, float reach, IEnumerable<Passage> passages, LandmarkSolids solids, Func<double, double, double> ground)
    {
        var at = new Vector2((float)x, (float)z);
        foreach (var site in Sites)
            if (site.Clear > 0 && at.DistanceTo(site.At) < site.Clear + reach) return true;
        foreach (var passage in passages)
        {
            if (passage.Deck(x, z)) return true;
            foreach (var mouth in passage.Mouths)
                if (at.DistanceTo(mouth) < Approach + reach) return true;
        }
        return Covered(x, z, reach, passages, solids, ground);
    }

    /// <summary>Banks of loose ground take the linear colour of the soil they lie on.</summary>
    internal void Raise(Site site, LandmarkModel model, Func<double, double, double> ground, Func<double, double, Color> soil, Passage? passage = null)
    {
        var anchor = Pose(site.At, site.Yaw, ground);
        var root = new Node3D { Name = site.Model, Transform = anchor };
        AddChild(root);
        if (model.Bores.Length > 0) passage ??= Dig(model, anchor, ground);
        if (passage != null) Passages.Add(passage);
        var solid = Solid.Value;
        if (passage is { Holes.Length: > 0 })
        {
            // Walls in an opening have no soil against them.
            _open.Add(solid = (ShaderMaterial)solid.Duplicate());
            Holes.Cut(solid, passage);
        }
        var placed = model.Places.ToLookup(place => place.Part);
        foreach (var part in model.Parts.Values)
        {
            var laid = part;
            bool stands = placed.Contains(part.Name);
            if (part.Seat != LandmarkModel.Seat.Rigid && !stands) laid = laid with { Points = Drape(part, anchor, ground, passage) };
            if (part.Look == LandmarkModel.Look.Soft) laid = laid with { Shade = Match(part, anchor, soil) };
            var mesh = LandmarkModel.Mesh(laid);
            // Nothing lies below a tunnel floor.
            var shadow = part.Look is LandmarkModel.Look.Solid or LandmarkModel.Look.Rock && part.Seat != LandmarkModel.Seat.Floor ? LandmarkModel.Shadow(laid) : null;
            bool turns = model.Marks.TryGetValue(part.Name, out var hub);
            if (!stands) Set(Transform3D.Identity, 1);
            foreach (var place in placed[part.Name]) Set(anchor.AffineInverse() * Stand(place, anchor, Below(part.Seat)), place.Light);

            void Set(Transform3D pose, float light)
            {
                Hang(root, part, part.Look == LandmarkModel.Look.Solid ? solid : Paints[part.Look].Value, mesh, shadow, pose, light);
                if (turns) Turn((Node3D)root.GetChild(-1), part, hub);
            }
        }
        foreach (var pose in Poses(model, anchor, ground, passage)) Solids.Add(pose.Solid, pose.Pose);
        if (model.Marks.TryGetValue("blowhole", out var vent)) root.AddChild(Spout(vent.At));

        Func<double, double, double> Below(LandmarkModel.Seat seat) => seat == LandmarkModel.Seat.Lined ? passage!.Foot : ground;
    }

    /// <summary>Where the solids of a landmark stand. A headless game needs only these
    /// and the tunnels.</summary>
    internal static IEnumerable<(LandmarkModel.Solid Solid, Transform3D Pose)> Poses(LandmarkModel model, Transform3D anchor,
        Func<double, double, double> ground, Passage? passage)
    {
        var placed = model.Places.ToLookup(place => place.Part);
        foreach (var solid in model.Solids)
        {
            var below = solid.Seat == LandmarkModel.Seat.Lined ? passage!.Foot : ground;
            if (placed.Contains(solid.Part))
                foreach (var place in placed[solid.Part]) yield return (solid, Stand(place, anchor, below));
            else if (solid.Seat == LandmarkModel.Seat.Rigid) yield return (solid, anchor);
            else if (solid.Seat == LandmarkModel.Seat.Sea) yield return (solid, anchor with { Origin = anchor.Origin with { Y = 0 } });
            else
            {
                var p = anchor * solid.At;
                yield return (solid, anchor with { Origin = anchor.Origin with { Y = (float)below(p.X, p.Z) } });
            }
        }
    }

    private void Turn(Node3D node, LandmarkModel.Part part, (Vector3 At, Vector3 Toward) hub)
    {
        node.Transform = node.Transform.TranslatedLocal(hub.At);
        // No two mills keep step.
        _turning.Add((node, node.Transform, hub.Toward, Rates[part.Name] * (1 + .13f * (_turning.Count % 4))));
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

    private ShaderMaterial? _spout;

    // The puffs of the jet all start at the shaft. The shader moves them.
    private MultiMeshInstance3D Spout(Vector3 at)
    {
        _spout = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/spout.gdshader"), RenderPriority = 1 };
        var puffs = new MultiMesh { TransformFormat = MultiMesh.TransformFormatEnum.Transform3D, Mesh = new QuadMesh { Size = Vector2.One * 2 }, InstanceCount = 60 };
        for (int i = 0; i < puffs.InstanceCount; i++) puffs.SetInstanceTransform(i, Transform3D.Identity);
        return new MultiMeshInstance3D
        {
            Name = "spout", Multimesh = puffs, Position = at, MaterialOverride = _spout, CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
            CustomAabb = new(-12, -2, -12, 24, 24, 24), VisibilityRangeEnd = 1500
        };
    }

    /// <summary>Turn what turns and light the lamps. The angle follows from the
    /// clock of the ride alone, so every rider sees the same beam.</summary>
    internal void Animate(double clock, float dusk)
    {
        foreach (var (node, rest, axis, rate) in _turning) node.Transform = rest * new Transform3D(new Basis(axis, (float)(clock * rate % Math.Tau)), Vector3.Zero);
        if (_spout != null)
        {
            var (_, age, force) = Blast(clock);
            _spout.SetShaderParameter("since", (float)age);
            _spout.SetShaderParameter("force", (float)force);
        }
        // The foot of everything is as wet as the ground around it.
        float surf = (float)(clock % Swell.Period);
        Set(LandmarkModel.Look.Soft, "surf_seconds", surf);
        Strewn?.Wet(surf);
        if (dusk == _dusk) return;
        _dusk = dusk;
        Set(LandmarkModel.Look.Beam, "dusk", dusk);
        foreach (var node in _night) node.Visible = dusk > .02f;
        // A pool of light on ground that the sun still reaches would cost its price for nothing.
        foreach (var lamp in _lamps)
        {
            lamp.Visible = dusk > .4f;
            lamp.LightEnergy = 26 * dusk;
        }

        void Set(LandmarkModel.Look other, StringName key, float value)
        {
            if (Solid.IsValueCreated) Solid.Value.SetShaderParameter(key, value);
            foreach (var paint in _open) paint.SetShaderParameter(key, value);
            if (Paints[other].IsValueCreated) Paints[other].Value.SetShaderParameter(key, value);
        }
    }

    // Shadows fall beyond a hundred metres only from the baked light.
    private static void Hang(Node3D root, LandmarkModel.Part part, ShaderMaterial paint, Mesh mesh, Mesh? shadow, Transform3D pose, float light)
    {
        var item = new MeshInstance3D
        {
            Name = part.Name,
            Mesh = mesh,
            Transform = pose,
            MaterialOverride = paint,
            VisibilityRangeBegin = part.Begin,
            VisibilityRangeEnd = part.Range,
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off
        };
        if (light < 1 && part.Look == LandmarkModel.Look.Solid) item.SetInstanceShaderParameter("within", light);
        root.AddChild(item);
        // The sun does not reach what lies deep in a tunnel.
        if (shadow != null && part.Begin < 60 && light > .4f)
            item.AddChild(new MeshInstance3D
            {
                Mesh = shadow, MaterialOverride = Dark.Value, CastShadow = GeometryInstance3D.ShadowCastingSetting.ShadowsOnly,
                VisibilityRangeEnd = part.Range > 0 ? Math.Min(part.Range, 160) : 160
            });
    }

    internal static Transform3D Pose(Vector2 at, float yaw, Func<double, double, double> ground) =>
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

    // Heights in the model of a cutting, see kit.py.
    private const double Fixed = 40, Tall = 41;

    /// <summary>Lift each vertex by the ground below it or the floor of its tunnel.</summary>
    private static Vector3[] Drape(LandmarkModel.Part part, Transform3D anchor, Func<double, double, double> ground, Passage? passage)
    {
        var laid = new Vector3[part.Points.Length];
        Parallel.For(0, laid.Length, i =>
        {
            var point = part.Points[i];
            var p = anchor * point;
            double hill = part.Seat is LandmarkModel.Seat.Lined or LandmarkModel.Seat.Floor ? 0 : ground(p.X, p.Z), height = point.Y + hill;
            if (part.Seat == LandmarkModel.Seat.Sea) height = point.Y;
            else if (part.Seat == LandmarkModel.Seat.Floor) height = passage!.Bed(p.X, p.Z);
            else if (part.Seat != LandmarkModel.Seat.Draped)
            {
                double floor = passage!.Foot(p.X, p.Z);
                height = part.Seat == LandmarkModel.Seat.Lined || point.Y <= 0 ? floor + point.Y
                    : point.Y > Fixed ? hill + point.Y - Tall : Math.Min(floor + point.Y, Math.Max(floor, hill));
            }
            laid[i] = point with { Y = (float)(height - anchor.Origin.Y) };
        });
        return laid;
    }

    /// <summary>The tunnels of a landmark, moved from its plan to the map.</summary>
    internal static Passage Dig(LandmarkModel model, Transform3D anchor, Func<double, double, double> ground)
    {
        (double X, double Z) Turned(double x, double z)
        {
            var p = anchor.Basis * new Vector3((float)x, 0, (float)z);
            return (p.X, p.Z);
        }
        var plans = Array.ConvertAll(model.Bores, bore => bore with
        {
            Line = Array.ConvertAll(bore.Line, at =>
            {
                var (x, z) = Turned(at.X, at.Z);
                return at with { X = x + anchor.Origin.X, Z = z + anchor.Origin.Z };
            })
        });
        var holes = Array.ConvertAll(model.Holes, hole =>
        {
            var (x, z) = Turned(hole.X, hole.Z);
            var (a, b) = Turned(hole.TurnX, hole.TurnZ);
            return hole with { X = x + anchor.Origin.X, Z = z + anchor.Origin.Z, TurnX = a, TurnZ = b };
        });
        return new(plans, holes, ground, anchor.Origin.Y);
    }
}
