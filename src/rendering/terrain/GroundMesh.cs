#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Simulation.Vehicles;

namespace Slipcrest.Runtime;

public partial class GroundMesh : MeshInstance3D
{
    public const int GRID = 144;
    public const int NEAR_GRID = 192;
    public const int FINE_GRID = 224;
    // A rolling array keeps the actual cut and compaction channels in sync.
    // The extra sample on two edges lets hardware bilinear filtering span seams.
    public const int W = 24;
    public const int SIDE = Sand.TILE + 1;
    public static ImageTexture sand_table = default;
    public static ArrayMesh rings = default;
    public static ArrayMesh reduced = default;
    public static ArrayMesh shade_rings = default;
    public static ArrayMesh shade_reduced = default;
    public MeshInstance3D caster;
    public Sand model;
    public int revision = -1;
    public ShaderMaterial material;
    private static readonly Shader Dunes = GD.Load<Shader>("res://shaders/sand.gdshader");
    private static readonly Shader Woods = GD.Load<Shader>("res://shaders/sand_woods.gdshader");
    public ShaderMaterial drift = new ShaderMaterial();
    private ForestView _woodland;
    private Turf _turf;
    private readonly ShaderMaterial _blades = new();
    public Undergrowth plants = new Undergrowth();
    public ShaderMaterial grass = new ShaderMaterial();
    public ShaderMaterial scrub = new ShaderMaterial();
    public ShaderMaterial gravel = new ShaderMaterial();
    public GroundMaterial outcrops = new GroundMaterial();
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
    public static ArrayMesh clipmap(bool lean, bool shadows)
    {
        var p = new List<Vector3>();
        var idx = new List<int>();
        int previous = 0;
        // The depth pass samples the identical displacement shader with one
        // quad per four visible quads. Two coarse outer rings project
        // long cliff shadows onto moving riders at low sun angles.
        int stride = shadows ? 2 : 1;
        for (int level = -2; level < (shadows ? 9 : 13); level++)
        {
            int width = GRID;
            if (level <= -1 || level == 2)
            {
                width = NEAR_GRID;
            }
            else if (new GArray { 0, 1 }.Contains(level))
            {
                width = FINE_GRID;
            }
            if (lean)
            {
                // Preserve pitch at the tyres and the outer skyline. Spend fewer
                // vertices on sub-pixel relief between them.
                width = level < 6 ? width / 2 : width * 3 / 4;
            }
            width /= stride;
            int half = width / 2;
            int hole = previous / 4;
            previous = width;
            double s = Sand.PITCH * .25 * (1 << (level + 2));
            // Keep the seam vertices, skip the unused interior of each ring.
            // One row of offsets is enough to stitch to the row above.
            int[] row = Array.Empty<int>();
            Array.Resize(ref row, width + 1);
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
        GArray arr = new GArray();
        arr.Resize((int)Mesh.ArrayType.Max);
        arr[(int)Mesh.ArrayType.Vertex] = p.ToArray();
        arr[(int)Mesh.ArrayType.Index] = idx.ToArray();
        float[] tangents = Array.Empty<float>();
        Array.Resize(ref tangents, 4 * p.Count);
        Vector3[] normals = Array.Empty<Vector3>();
        Array.Resize(ref normals, p.Count);
        Array.Fill(normals, Vector3.Up);
        for (int i = 0; i < p.Count; i++)
        {
            tangents[4 * i] = 1.0f;
            tangents[4 * i + 3] = 1.0f;
        }
        arr[(int)Mesh.ArrayType.Normal] = normals;
        arr[(int)Mesh.ArrayType.Tangent] = tangents;
        ArrayMesh result = new ArrayMesh();
        result.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arr);
        return result;
    }

    public void setup(Sand world, int layer) => setup(world, layer, null);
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
        material.Shader = Dunes;
        // Compile the woodland ground while the garage is up. It is never in view.
        AddChild(new MeshInstance3D
        {
            Mesh = rings,
            MaterialOverride = new ShaderMaterial { Shader = Woods },
            CustomAabb = new Aabb(new Vector3(0, -9000, 0), Vector3.One),
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
        });
        GroundMaterial.bind(material);
        material.SetShaderParameter("estuary_map", GroundMaterial.COAST);
        material.SetShaderParameter("reef_map", model.reef_texture());
        if (sand_table == null)
        {
            sand_table = SandDetail.CreateTable();
        }
        material.SetShaderParameter("sand_table", sand_table);
        material.SetShaderParameter("wind_forms", GD.Load<Texture2D>("res://assets/sand/ripples.png"));
        material.SetShaderParameter("wind_crests", GD.Load<Texture2D>("res://assets/sand/crests.png"));
        material.SetShaderParameter("mineral_grains", GD.Load<Texture2D>("res://assets/sand/grain.jpg"));
        material.SetShaderParameter("mineral_relief", GD.Load<Texture2D>("res://assets/sand/minerals.jpg"));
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
        plants.setup(layer, CustomAabb, grass, scrub, this);
        AddChild(Gravel.scatter(layer, CustomAabb, gravel));
        ImageTexture height_data = ContactBed.survey();
        _blades.Shader = GD.Load<Shader>("res://shaders/turf.gdshader");
        _blades.SetShaderParameter("sand_table", sand_table);
        GroundMaterial.bind(_blades);
        foreach (ShaderMaterial mat in new ShaderMaterial[] { material, gravel, drift, _blades })
        {
            mat.SetShaderParameter("contact_bed", height_data);
        }
        _turf = new Turf(this, _blades);
        bind_surface("height_tex", model.texture());
        bind_surface("relief_tex", model.relief_texture());
        bind_surface("drift_tex", model.drift_texture());
        bind_surface("loam_tex", model.loam_texture());
        bind_surface("cliff_foot", model.cliff_texture());
        bind_surface("flow_tex", model.flow_texture());
        bind_surface("horizon_tex", model.shadow_texture());
        bind_surface("twilight_tex", model.twilight_texture());
        bind_surface("park_height", model.park_texture());
        bind_surface("park_light", model.light_texture());
        tracks.Setup(shared);
        _bind_tracks();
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

    public void bind_surface(StringName key, Variant value)
    {
        material.SetShaderParameter(key, value);
        drift.SetShaderParameter(key, value);
        grass.SetShaderParameter(key, value);
        scrub.SetShaderParameter(key, value);
        gravel.SetShaderParameter(key, value);
        _blades.SetShaderParameter(key, value);
        LifeShapes.rock.SetShaderParameter(key, value);
    }

    public void detail(bool lean)
    {
        // Retain all 15 rings including the finer display mesh at the tires.
        // Only the radius of each transition changes, including the last
        // ring which still reaches past the far clip plane on both axes.
        ArrayMesh target = lean ? reduced : rings;
        if (Mesh != target)
        {
            Mesh = target;
            caster.Mesh = lean ? shade_reduced : shade_rings;
            material.SetShaderParameter("ring_scale", lean ? .5 : 1.0);
        }
    }

    public void atmosphere(int index)
    {
        bind_surface("climate", index);
    }

    public void sunlight(double gold, double night)
    {
        bind_surface(EveningUniform, new Vector2((float)gold, (float)night));
    }

    public void wind_at(Vector4 flow)
    {
        _woodland?.Wind(flow);
        _blades.SetShaderParameter(FlowUniform, flow);
        drift.SetShaderParameter(FlowUniform, flow);
        grass.SetShaderParameter(FlowUniform, flow);
        scrub.SetShaderParameter(FlowUniform, flow);
    }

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
        material.SetShaderParameter(SurfSeconds, (float)(seconds % Simulation.Terrain.Surf.Period));

    private Vector2I _stand = new(int.MaxValue, 0);

    // Peat within reach of the loam bed, which fades out 150 m from the rider.
    private static bool Wooded(Vector3 at)
    {
        if (at.Z > -1800) return false;
        for (int j = -3; j <= 3; j++)
            for (int i = -3; i <= 3; i++)
                if (Simulation.Terrain.Coast.Sample(at.X + i * 45, at.Z + j * 45).X > .14f) return true;
        return false;
    }

    public void sync(Vector3 pos)
    {
        if (_woodland == null && ForestView.Prepare(pos.Z)) _woodland = new ForestView(this, _blades);
        wind_at(model.wind_frame);
        if (pos.Z < -1440) TimeSurf(model.soil.SeaClock);
        var stand = new Vector2I(Mathf.FloorToInt(pos.X / 16), Mathf.FloorToInt(pos.Z / 16));
        if (stand != _stand)
        {
            _stand = stand;
            var ground = Wooded(pos) ? Woods : Dunes;
            if (material.Shader != ground) material.Shader = ground;
        }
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
            material.SetShaderParameter("flooded", model.field.Flooded);
            bind_surface("weather", model.weather_texture());
            bind_surface("phase", model.phase);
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
