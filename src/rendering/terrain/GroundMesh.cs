#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Rendering.Effects;
using Slipcrest.Rendering.Terrain;

namespace Slipcrest.Runtime;

public partial class GroundMesh : MeshInstance3D
{
    // Cells across each ring, finest first. Triangles smaller than a few pixels cost far more
    // than they show, so the two finest only lie under the wheels. A cell of a narrow ring covers
    // more of the picture, so the walls in the middle distance get wide ones. A ring must stay wider than 0.7 of the
    // one inside it, or the two would meet before the seam has closed. The lean mesh has half
    // the cells out to 400 m and the same ones beyond.
    private static readonly int[] Full = [64, 64, 176, 192, 160, 144, 176, 208, 208, 160, 112, 96, 160, 112, 88];
    private static readonly int[] Lean = [32, 32, 88, 96, 80, 72, 88, 104, 104, 80, 112, 96, 160, 112, 88];
    private const int ShadowRings = 11;
#if DEBUG
    public static int NEAR_GRID => Full[0];
#endif
    // A rolling array keeps the actual cut and compaction channels in sync.
    // The extra sample on two edges lets hardware bilinear filtering span seams.
    public const int W = 24;
    public static ImageTexture sand_table = default;
    public static ArrayMesh rings = default;
    public static ArrayMesh reduced = default;
    public static ArrayMesh shade_rings = default;
    public static ArrayMesh shade_reduced = default;
    public MeshInstance3D caster;
    public Sand model;
    public int revision = -1;
    public ShaderMaterial material;
    // Only near a tunnel may the ground discard, and only near rain or wet ground does it know mud and
    // puddles. Either costs time even where it draws nothing, so each has a shader of its own.
    private static readonly Shader[] Kinds = [GD.Load<Shader>("res://shaders/ground.gdshader"), null, null, null];
    private const double WetReach = 2000;
    public ShaderMaterial drift = new ShaderMaterial();
    private ForestView _woodland;
    private Turf _turf;
    private readonly ShaderMaterial _blades = new();
    private StormGrains _grains;
    private Raindrops _drops;
    public Undergrowth plants = new Undergrowth();
    public ShaderMaterial grass = new ShaderMaterial();
    public ShaderMaterial scrub = new ShaderMaterial();
    public ShaderMaterial gravel = new ShaderMaterial();
    public const int FAR_WIDTH = 32;
    public TrackAtlas tracks = new TrackAtlas();
    public Texture2DArray cuts;
    public Texture2DArray density;
    public Texture2DArray substrate;

    // The 3.75 m centre covers the axles of the long-wheelbase truck at rest.
    // At half cell spacing, bilinear interpolation can describe individual rut
    // walls between the stored samples. The volume and contact grid are unchanged.
    public static ArrayMesh clipmap() => clipmap(false);
    public static ArrayMesh clipmap(bool lean) => clipmap(lean, false);
    public static ArrayMesh clipmap(bool lean, bool shadows) => Concentric(lean ? Lean : Full, shadows);
    public static ArrayMesh Concentric(int[] widths, bool shadows)
    {
        var p = new List<Vector3>();
        var reach = new List<Vector2>();
        var idx = new List<int>();
        int previous = 0;
        // The depth pass samples the identical displacement shader with one
        // quad per four visible quads. Two coarse outer rings project
        // long cliff shadows onto moving riders at low sun angles.
        int stride = shadows ? 2 : 1;
        for (int ring = 0; ring < (shadows ? ShadowRings : widths.Length); ring++)
        {
            int width = widths[ring];
            // The shader closes the seam to the next ring from this half width. The one of the
            // next ring, in the same cells, tells it where the seam after that begins.
            var span = new Vector2(width / 2, ring + 1 < widths.Length ? widths[ring + 1] : 1e6f);
            width /= stride;
            int half = width / 2;
            int hole = previous / 4;
            previous = width;
            double s = Sand.PITCH * .25 * (1 << ring);
            // Keep the seam vertices, skip the unused interior of each ring.
            // One row of offsets is enough to stitch to the row above.
            var row = new int[width + 1];
            for (int iz = -half; iz < half + 1; iz++)
            {
                int left_top = 0;
                for (int ix = -half; ix < half + 1; ix++)
                {
                    if (Math.Abs(ix) < hole && Math.Abs(iz) < hole)
                    {
                        continue;
                    }
                    int top = row[ix + half];
                    int here = p.Count;
                    row[ix + half] = here;
                    p.Add(new Vector3((float)(ix * s * stride), (float)(shadows ? -s : s), (float)(iz * s * stride)));
                    reach.Add(span);
                    if (ix > -half && iz > -half && (ix <= -hole || ix > hole || iz <= -hole || iz > hole))
                    {
                        idx.Add(left_top);
                        idx.Add(top);
                        idx.Add(here - 1);
                        idx.Add(top);
                        idx.Add(here);
                        idx.Add(here - 1);
                    }
                    left_top = top;
                }
            }
        }
        var up = new Vector3[p.Count];
        Array.Fill(up, Vector3.Up);
        var result = new ArrayMesh();
        result.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, Arrays([.. p], up, [.. reach], [.. idx]));
        return result;
    }

    // Every mesh of the ground has the same kind of points, so that one pipeline draws them all.
    internal static GArray Arrays(Vector3[] points, Vector3[] normals, Vector2[] reach, int[] index)
    {
        GArray arr = new GArray();
        arr.Resize((int)Mesh.ArrayType.Max);
        arr[(int)Mesh.ArrayType.Vertex] = points;
        arr[(int)Mesh.ArrayType.TexUV] = reach;
        arr[(int)Mesh.ArrayType.Index] = index;
        var tangents = new float[4 * points.Length];
        for (int i = 0; i < points.Length; i++)
        {
            tangents[4 * i] = 1.0f;
            tangents[4 * i + 3] = 1.0f;
        }
        arr[(int)Mesh.ArrayType.Normal] = normals;
        arr[(int)Mesh.ArrayType.Tangent] = tangents;
        return arr;
    }

    public void setup(Sand world, int layer, TrackAtlas shared)
    {
        model = world;
        Layers = (uint)layer;
        if (rings == null)
        {
            rings = clipmap();
            reduced = clipmap(true);
            shade_rings = clipmap(false, true);
            shade_reduced = clipmap(true, true);
        }
        Mesh = rings;
        CustomAabb = new Aabb(new Vector3(-7600, -160, -7600), new Vector3(15200, 580, 15200));
        material = new ShaderMaterial();
        material.Shader = Kinds[0];
        IslandMaps.Ensure();
        GroundMaterial.Ground(material);
        material.SetShaderParameter("estuary_map", GroundMaterial.COAST);
        if (sand_table == null)
        {
            sand_table = SandDetail.CreateTable();
        }
        material.SetShaderParameter("wind_forms", GD.Load<Texture2D>("res://assets/sand/ripples.png"));
        material.SetShaderParameter("mineral_relief", GD.Load<Texture2D>("res://assets/sand/minerals.png"));
        material.SetShaderParameter("silt_albedo", GD.Load<Texture2D>("res://assets/study/silt_albedo.jpg"));
        material.SetShaderParameter("silt_n", GD.Load<Texture2D>("res://assets/study/silt_n.jpg"));
        material.SetShaderParameter("silt_h", GD.Load<Texture2D>("res://assets/study/silt_h.jpg"));
        material.SetShaderParameter("shoal_albedo", GD.Load<Texture2D>("res://assets/study/shoal_albedo.jpg"));
        material.SetShaderParameter("shoal_n", GD.Load<Texture2D>("res://assets/study/shoal_n.jpg"));
        material.SetShaderParameter("shoal_h", GD.Load<Texture2D>("res://assets/study/shoal_h.jpg"));
        // Two populations of world-anchored wisps, each with a 21x21 window.
        // Both views reconstruct identical cells wherever their windows overlap.
        MultiMeshInstance3D dust = new MultiMeshInstance3D();
        dust.CastShadow = GeometryInstance3D.ShadowCastingSetting.Off;
        dust.Layers = (uint)layer;
        dust.CustomAabb = CustomAabb;
        dust.Multimesh = new MultiMesh();
        dust.Multimesh.TransformFormat = MultiMesh.TransformFormatEnum.Transform3D;
        QuadMesh ribbon = new QuadMesh();
        ribbon.SubdivideWidth = 5;
        dust.Multimesh.Mesh = ribbon;
        dust.Multimesh.InstanceCount = 2 * 21 * 21;
        for (int i = 0; i < dust.Multimesh.InstanceCount; i++)
        {
            dust.Multimesh.SetInstanceTransform(i, Transform3D.Identity);
        }
        drift.Shader = GD.Load<Shader>("res://shaders/blowing_sand.gdshader");
        dust.MaterialOverride = drift;
        AddChild(dust);
        AddChild(_grains = new StormGrains((uint)layer));
        AddChild(_drops = new Raindrops((uint)layer));
        plants.setup(layer, grass, scrub, this);
        AddChild(Gravel.scatter(layer, CustomAabb, gravel));
        _blades.Shader = GD.Load<Shader>("res://shaders/turf.gdshader");
        GroundMaterial.Lumps(_blades);
        _turf = new Turf(this, _blades);
        tracks.Setup(shared);
        _bind_tracks();
        bind_surface("sand_table", sand_table);
        bind_surface("distant_count", FAR_WIDTH);
        bind_surface("patch_count", W);
        bind_surface("cell_pitch", Sand.PITCH);
        MaterialOverride = material;
        CastShadow = GeometryInstance3D.ShadowCastingSetting.Off;
        caster = new MeshInstance3D();
        caster.Layers = (uint)layer;
        caster.Mesh = shade_rings;
        caster.MaterialOverride = material;
        caster.CustomAabb = new Aabb(new Vector3(-732, -160, -732), new Vector3(1464, 580, 1464));
        caster.CastShadow = GeometryInstance3D.ShadowCastingSetting.ShadowsOnly;
        AddChild(caster);
        Walls.Surround(this, material);
    }

    private readonly Vector4[] anchors = new Vector4[12];
    private static readonly StringName FootprintsUniform = "footprints";
    private static readonly StringName VehiclesUniform = "vehicles";
    private static readonly StringName FlowUniform = "flow";
    private static readonly StringName PatchCenterUniform = "patch_center";
    private static readonly StringName TrackOriginUniform = "track_origin";
    private static readonly StringName EveningUniform = "evening";

    // Sky occlusion under a body and its tires. Use the displayed axles, including
    // steering and suspension history during replay. The world-space samples are
    // identical for both players and are never fed back to the terrain solver.
    public void contact(GArray rigs)
    {
        Array.Clear(anchors);
        int count = 0;
        foreach (Variant rigValue in rigs)
        {
            VehicleRig rig = rigValue.As<VehicleRig>();
            if (!rig.Visible)
            {
                continue;
            }
            Machine m = rig.vehicle;
            int i = 6 * count;
            Vector3 p = rig.GlobalPosition;
            Vector3 axis = rig.GlobalBasis.Z;
            anchors[i] = new Vector4(p.X, p.Y, p.Z, (float)m.body_radius);
            anchors[i + 1] = new Vector4(axis.X, axis.Z, (float)(m.wheelbase * .71), (float)m.com);
            var wheels = m.physics.Wheels;
            for (int k = 0; k < wheels.Length; k++)
            {
                Vector3 hub = rig.gear.HubPosition(k);
                anchors[i + 2 + k] = new Vector4(hub.X, hub.Y, hub.Z, (float)wheels[k].radius);
            }
            count += 1;
        }
        _woodland?.Contact(anchors,count);
        material.SetShaderParameter(FootprintsUniform, anchors);
        material.SetShaderParameter(VehiclesUniform, count);
    }

    private readonly Holes _holes = new();
    private Shader _worn;

    private static Shader Kind(bool cut, bool wet) => Kinds[(cut ? 1 : 0) + (wet ? 2 : 0)] ??= new Shader
    {
        Code = Kinds[0].Code.Replace("void fragment(){", (cut ? "#define CUT\n" : "") + (wet ? "#define WET\n" : "") + "void fragment(){")
    };

    // One small triangle in each of them, drawn behind the loading cover.
    internal static void Sample(Node3D samples)
    {
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, Arrays([Vector3.Zero, Vector3.Right, Vector3.Back], [Vector3.Up, Vector3.Up, Vector3.Up], new Vector2[3], [0, 1, 2]));
        for (int i = 0; i < Kinds.Length; i++)
            samples.AddChild(new MeshInstance3D { Mesh = mesh, MaterialOverride = new ShaderMaterial { Shader = Kind((i & 1) > 0, i > 1) }, CustomAabb = new Aabb(-Vector3.One, Vector3.One * 2) });
    }

    public void bind_surface(StringName key, Variant value)
    {
        material.SetShaderParameter(key, value);
        drift.SetShaderParameter(key, value);
        grass.SetShaderParameter(key, value);
        scrub.SetShaderParameter(key, value);
        gravel.SetShaderParameter(key, value);
        _blades.SetShaderParameter(key, value);
        if (Array.IndexOf(Tracks, key) < 0) return;
        foreach (var plant in plants.Ridden) plant.SetShaderParameter(key, value);
    }

    // What tracks.gdshaderinc needs.
    private static readonly StringName[] Tracks = [PatchCenterUniform, TrackOriginUniform, "track_layers", "distant_cuts", "cuts", "density_grid", "distant_count", "patch_count", "cell_pitch"];

    // Both meshes have the same rings, down to the finest at the tires. During a ride the seams
    // of the full one first draw in to half their radius. Then it has the very shape of the lean
    // one, and the two can change places unseen.
    private bool _lean;
    private double _share = 1;

    public void detail(bool lean) => Detail(lean, false);

    internal void Detail(bool lean, bool slowly)
    {
        _lean = lean;
        if (!slowly) Share(lean ? .5 : 1);
    }

    internal void Ease(double dt)
    {
        double goal = _lean ? .5 : 1;
        if (_share != goal) Share(Mathf.MoveToward(_share, goal, dt / 6));
    }

    private void Share(double share)
    {
        _share = share;
        bool lean = share <= .5;
        Mesh = lean ? reduced : rings;
        caster.Mesh = lean ? shade_reduced : shade_rings;
        material.SetShaderParameter("ring_share", lean ? 1 : share);
        material.SetShaderParameter("walls_from", 94 + 93 * Math.Max(share, .5));
    }

    public void atmosphere(int index)
    {
        bind_surface("climate", index);
        _grains.Climate(index);
        _drops.Climate(index);
    }

    public void sunlight(double gold, double night)
    {
        bind_surface(EveningUniform, new Vector2((float)gold, (float)night));
    }

    // The blowing sand finds the storm at each wisp, so it only needs the steady wind.
    public void wind_at(Vector4 steady) => drift.SetShaderParameter(FlowUniform, steady);

    public void _bind_tracks()
    {
        cuts = tracks.Cuts;
        density = tracks.Density;
        substrate = tracks.Substrate;
        bind_surface("track_layers", tracks.Addresses);
        bind_surface("distant_cuts", tracks.Distant);
        bind_surface("cuts", cuts);
        bind_surface("density_grid", density);
        bind_surface("substrate_grid", substrate);
    }

    public override void _ExitTree()
    {
        tracks.Detach();
        revision = -1;
    }

    private static readonly StringName SurfSeconds = "surf_seconds";
    internal void TimeSurf(double seconds) =>
        material.SetShaderParameter(SurfSeconds, (float)(seconds % Simulation.Terrain.Swell.Period));

    public void sync(Vector3 pos)
    {
        if (_woodland == null)
        {
            _woodland = new ForestView(this, _blades);
            foreach (var key in Tracks) _woodland.Cover.SetShaderParameter(key, _blades.GetShaderParameter(key));
            plants.Ridden.Add(_woodland.Cover);
        }
        wind_at(model.wind_frame);
        _grains.Follow(model.soil, pos);
        _drops.Follow(model.soil, pos, _grains.Speed);
        TimeSurf(model.soil.SeaClock);
        _holes.Sync(this, new(pos.X, pos.Z));
        var kind = Kind(_holes.Near, model.soil.Weather.Near(pos.X, pos.Z, WetReach));
        if (kind != _worn) material.Shader = _worn = kind;
        Position = new Vector3(pos.X, 0, pos.Z);
        bind_surface(PatchCenterUniform, new Vector2(pos.X, pos.Z));
        Vector2I center = new Vector2I((int)Math.Floor((double)(pos.X / Sand.SPAN)), (int)Math.Floor((double)(pos.Z / Sand.SPAN)));
        bool reset = revision != model.revision;
        plants.sync(model, new Vector2(pos.X, pos.Z), reset);
        _woodland?.Sync(model, new Vector2(pos.X, pos.Z), reset, plants.reduced);
        _turf.Sync(pos.X, pos.Z, plants.reduced);
        if (reset)
        {
            revision = model.revision;
        }
        if (tracks.Sync(model.soil, center, revision, reset))
        {
            if (cuts != tracks.Cuts)
            {
                _bind_tracks();
            }
            bind_surface(TrackOriginUniform, tracks.Origin);
        }
    }
}
