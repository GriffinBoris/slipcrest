#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using FileAccess = Godot.FileAccess;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;

namespace Slipcrest.Runtime;

public partial class Sand : RefCounted
{
    public const int N = 4096;
    public const double STEP = 4.0;
    public const double PERIOD = N * STEP;
    public const int TILE = 128;
    public const double PITCH = 0.0390625;
    public const double SPAN = TILE * PITCH;
    // Keep the working set small. Distant, undisturbed cuts remain lossless
    // Zstandard records until a tire, a landing or a moving slope reaches them.
    public const int RESIDENT = 1024;
    public const int MAX_TILES = 32768;
    public const int MAX_COLD_BYTES = 192 * 1024 * 1024;
    public SandSimulation soil = new SandSimulation();
    public int resident_limit
    {
        get => soil.ResidentLimit;
        set => soil.ResidentLimit = value;
    }
    public GDict archived;
    public int cold_bytes
    {
        get => (int)soil.ColdBytes;
    }
    public int edits
    {
        get => (int)soil.Edits;
    }
    public int pending_slopes
    {
        get => soil.Pending;
    }
    public bool grouped
    {
        get => soil.Grouped;
        set => soil.Grouped = value;
    }
    public bool busy
    {
        get => soil.Busy;
        set => soil.Busy = value;
    }
    public GrainWorld in_flight = new GrainWorld();
    // Set only around distant remote sweeps during a congested group ride.
    public bool bank_only
    {
        get => soil.BankOnly;
        set => soil.BankOnly = value;
    }
    public double tossed
    {
        get => soil.Tossed;
        set => soil.Tossed = value;
    }
    public double shifted
    {
        get => soil.Shifted;
        set => soil.Shifted = value;
    }
    public double clock
    {
        get => soil.Clock;
        set => soil.Clock = value;
    }
    public Vector4 wind_frame
    {
        get => soil.WindFrame;
    }
    public Vector3 air
    {
        get => soil.Air;
        set => soil.Air = value;
    }
    public static readonly Vector3 DOWNWIND = new Vector3(-.357f, 0.0f, .934f);
    // Immutable survey textures are shared across rescue, room and solo
    // worlds. Deformation pages and the seeded weather remain per-world.
    private static ImageTexture horizon;
    private static ImageTexture surface;
    private static ImageTexture region_height;
    private static ImageTexture region_layers;
    private static ImageTexture grade;
    private static Texture2DArray slabs, slab_light;
    private static ImageTexture surf_exposure;
    private static ImageTexture twilight;
    public bool storm
    {
        get => soil.Storm;
        set => soil.Storm = value;
    }
    public GDict tiles;
    // The signed volume and the amount of packed sand are independent. The
    // same groove can have a firm floor and a loose shoulder after a slide.
    public GDict packing;
    // The buried interface survives a slide or a second tire covering the rut.
    // R holds the deepest covered floor below the original sheet in metres.
    // G is its compaction before burial. Both are half floats. Only surface
    // elevation carries volume, so re-exposing a buried layer cannot add mass.
    public GDict substrate;
    public GDict dirty;
    public int touched
    {
        get => soil.Touched;
        set => soil.Touched = value;
    }
    public TerrainField field = new TerrainField();
    public VegetationWorld vegetation = new VegetationWorld();
    // The survey never changes. Fixtures also exercise other wind phases,
    // vegetation layouts and grain sequences against that same bed.
    public int world_seed => (int)soil.WindSeed;
    public int revision = 0;
    public RandomNumberGenerator grains = new RandomNumberGenerator();
    private static ImageTexture relief_map;
    private static ImageTexture flow_tex;
    private static ImageTexture loam_tex, cliff_foot;
    // The wind visits one interleaved strip of a patch at a time, independent of
    // the viewport. The lag before erosion preserves crisp just-laid tread.
    public const double FRESH_TIME = 20.0;
    public double blown
    {
        get => soil.Blown;
    }
    public double slid
    {
        get => soil.Slid;
    }
    public Godot.Collections.Array<Slough> slides = new();
    public double release_time
    {
        get => soil.ReleaseTime;
        set => soil.ReleaseTime = value;
    }
    public int local_lane
    {
        get => soil.LocalLane;
    }
    // Integrated downwind and lateral travel (xy) and their derivatives (zw).
    // One gust history for physics, blowing sand, tire spray and audio. Only
    // simulation time advances this history, so pauses and split views agree.
    // The day cycle carries a seeded gust front. Integrate its smooth ramp
    // analytically so grains, sky and replay have no jump when the wind shifts.
    public bool fronts
    {
        get => soil.FrontsEnabled;
        set => soil.FrontsEnabled = value;
    }
    public double sky_offset
    {
        get => soil.SkyOffset;
        set => soil.SkyOffset = value;
    }
    // A neighbouring clipmap tile borrows the first row/column. Interior
    // edits need one upload, not four. Direct image access dirties all seams.
    public const int EDGE_X = 1;
    public const int ALL_EDGES = 7;

    public Sand() : this(customSurface: false) { }
#if DEBUG
    public Sand(int seed) : this(customSurface: false, seed) { }
    public static Sand Create(int seed) => new(seed);
    public void reseed(int seed) => ResetBed(seed);
#endif

    // Derived surfaces can opt into their own bed and material sampling.
    private readonly bool _customSurface;
    private protected Sand(bool customSurface, int seed = 0)
    {
        archived = soil.Archived;
        tiles = soil.Tiles;
        packing = soil.Packing;
        substrate = soil.Substrate;
        dirty = soil.Dirty;
        soil.Limits(RESIDENT, MAX_TILES, MAX_COLD_BYTES);
        _customSurface = customSurface;
        soil.BindSurface(customSurface ? null : field);
        soil.BindContact(grains, in_flight, slides, field);
        ResetBed(seed);
    }

    public void resume_wind()
    {
        soil.ResumeWind();
    }

    public void wind_near(GArray riders)
    {
        if (clock < FRESH_TIME || soil.ResidentCount < 96 || riders.Count == 0)
        {
            return;
        }
        int slots = Math.Min(2, riders.Count);
        Vector3 pos = riders[(local_lane + 1) % slots].As<Machine>().p;
        wind_at(new Vector2I((int)Math.Floor((double)(pos.X / SPAN)), (int)Math.Floor((double)(pos.Z / SPAN))), slots);
    }

    public void wind_at(Vector2I key, int slots)
    {
        soil.WindAt(key, slots);
    }

    public void peel_bank(Vector2 at, Vector2 inward, double reach, double energy)
    {
        soil.Peel(slides, clock, at, inward, reach, energy);
    }

    public void Reset() => ResetBed(0);

    private void ResetBed(int seed)
    {
        vegetation.Clear();
        sky_offset = 0.0;
        slides.Clear();
        release_time = 0.0;
        soil.Reset(GetInstanceId());
        in_flight.clear();
        touched = 0;
        clock = 0.0;
        tossed = 0.0;
        shifted = 0.0;
        revision += 1;
        soil.Forest.Reset(seed, field);
        grains.Seed = (ulong)(seed ^ 0x3541);
        soil.SampleAir(storm, fronts, sky_offset, seed);
    }

    /// <summary>Which storm of the ride is under way and how many metres its wall has come.</summary>
    public Vector2 storm_progress(double t)
    {
        var storm = StormFront.At(t + sky_offset, soil.WindSeed);
        return new(storm.Pass, (float)(storm.Front - storm.Birth));
    }
    /// <summary>A point of that storm, off the middle of its track and behind its wall.</summary>
    public Vector2 storm_point(double t, double aside, double behind) =>
        StormFront.At(t + sky_offset, soil.WindSeed).Point(aside, behind);
    public double storm_due(double t, Vector3 p) => StormFront.At(t + sky_offset, soil.WindSeed).Due(p);

    public Vector4 airflow(double t)
    {
        return SandSimulation.Airflow(t, storm);
    }

    public Vector4 flow_at(double t, Vector3 p) => soil.FlowAt(t, p);
    public Vector3 air_at(Vector3 p) => soil.AirAt(p);
    public double veil(Vector3 p) => soil.Veil(p);

    public void sample_air()
    {
        soil.SampleAir(storm, fronts, sky_offset, soil.WindSeed);
    }

    public ImageTexture texture()
    {
        if (surface == null)
        {
            using var image = field.HeightImage();
            surface = ImageTexture.CreateFromImage(image);
        }
        return surface;
    }

    public ImageTexture region_height_texture()
    {
        if (region_height == null)
        {
            using var image = field.RegionHeightImage();
            region_height = ImageTexture.CreateFromImage(image);
        }
        return region_height;
    }

    public ImageTexture grade_texture()
    {
        if (grade == null)
        {
            using var image = field.GradeImage();
            grade = ImageTexture.CreateFromImage(image);
        }
        return grade;
    }

    // Whether the fine ground is on the GPU. Its light takes a moment to work out,
    // so loading gives it finished images.
    internal static bool Slabbed => slab_light != null;

    internal void LoadSlabs(Godot.Collections.Array<Image> light)
    {
        slabs = Stack(Slab.HeightImages());
        slab_light = Stack(light);
    }

    private static Texture2DArray Stack(Godot.Collections.Array<Image> layers)
    {
        var texture = new Texture2DArray();
        texture.CreateFromImages(layers);
        return texture;
    }

    public Texture2DArray slab_texture()
    {
        if (!Slabbed) LoadSlabs(new(Slab.All.Select(slab => slab.Light(field))));
        return slabs;
    }

    public Texture2DArray slab_light_texture()
    {
        slab_texture();
        return slab_light;
    }

    public ImageTexture reef_texture()
    {
        if (surf_exposure == null)
        {
            using var image = Image.CreateFromData(Coast.Strip, Coast.Rows * Coast.Pages / 2,
                false, Image.Format.Rg8, Coast.Reef);
            surf_exposure = ImageTexture.CreateFromImage(image);
        }
        return surf_exposure;
    }

    public ImageTexture twilight_texture()
    {
        if (twilight == null)
        {
            byte[] bytes = FileAccess.GetFileAsBytes("res://assets/sand/twilight.bin");
            using var image = Image.CreateFromData(2048, 2048, false, Image.Format.R8, bytes);
            twilight = ImageTexture.CreateFromImage(image);
        }
        return twilight;
    }

    public ImageTexture region_layers_texture()
    {
        if (region_layers == null)
        {
            using var image = field.RegionLayersImage();
            region_layers = ImageTexture.CreateFromImage(image);
            RenderingServer.GlobalShaderParameterSet("ridge_atlas", region_layers);
        }
        return region_layers;
    }

    public virtual double @base(double x, double z)
    {
        return field.Base(x, z);
    }

    public double _dunes(double x, double z)
    {
        return TerrainField.Dunes(x, z);
    }

    public double pixel(int i, int j)
    {
        return soil.Pixel(new Vector2I(i, j));
    }

    public virtual double offset(double x, double z)
    {
        return soil.Offset(x, z);
    }

    public ImageTexture relief_texture()
    {
        if (relief_map == null)
        {
            using var image = field.ReliefImage();
            image.GenerateMipmaps();
            relief_map = ImageTexture.CreateFromImage(image);
        }
        return relief_map;
    }

    public ImageTexture loam_texture()
    {
        if (loam_tex == null)
        {
            using var image = field.LoamImage();
            image.GenerateMipmaps();
            loam_tex = ImageTexture.CreateFromImage(image);
        }
        return loam_tex;
    }

    public ImageTexture cliff_texture()
    {
        if (cliff_foot == null)
        {
            using var image = Image.CreateFromData(768, 512, false, Image.Format.R8,
                FileAccess.GetFileAsBytes("res://assets/sand/cliff_foot.bin"));
            cliff_foot = ImageTexture.CreateFromImage(image);
        }
        return cliff_foot;
    }

    public ImageTexture flow_texture()
    {
        if (flow_tex == null)
        {
            using var image = field.FlowImage();
            flow_tex = ImageTexture.CreateFromImage(image);
        }
        return flow_tex;
    }

    public double wind_bed(double x, double z)
    {
        return field.WindBed(x, z);
    }

    public double playa(double x, double z)
    {
        return TerrainField.Playa(x, z);
    }

    // Prepared riding areas grade the natural surface using the same distance
    // field as the rendering shader. All other sites use the raw wind sheet.
    public virtual Vector2 sheet(double x, double z)
    {
        return field.Surface(x, z);
    }

    public double _base_level(double x, double z)
    {
        return @base(x, z) + sheet(x, z).X;
    }

    public virtual double height(double x, double z)
    {
        return soil.Height(x, z);
    }

    public virtual double tire_height(double x, double z)
    {
        return soil.TireHeight(x, z);
    }

    public double _packed(int i, int j)
    {
        return soil.PackedCell(new Vector2I(i, j));
    }

    public double packed(double x, double z)
    {
        return soil.Packed(x, z);
    }

    // Broad ribbons of loose sand alternating with wind-scoured crust. Keep the
    // training lines consistent. Both the pinning window and the waves wrap.
    public virtual double drift(double x, double z)
    {
        return field.Drift(x, z);
    }

    public virtual double _fresh(double x, double z)
    {
        return _looseness(x, z, sheet(x, z).Y);
    }

    public double _looseness(double x, double z, double softness)
    {
        return field.Loose(x, z, softness, !_customSurface);
    }

    public virtual Vector2 profile(double x, double z, double fresh)
    {
        return field.Profile(x, z, fresh);
    }

    public Vector2 _bed_profile(Vector2I cell)
    {
        double x = cell.X * PITCH;
        double z = cell.Y * PITCH;
        return profile(x, z, _fresh(x, z));
    }

    public double buried_floor(double x, double z)
    {
        return soil.BuriedFloor(x, z);
    }

    // X is available loose sand, Y is effective moisture and Z is the exposed
    // consolidated fraction. A partially refilled trench can be soft under the
    // tire even when it lies well below the original bed. All three quantities
    // are normalized indices. No moving water or separate mass enters the grid.
    public Vector3 strata(double x, double z)
    {
        Vector4 state = contact_layers(x, z, offset(x, z));
        return new Vector3(state.X, state.Y, state.Z);
    }

    // Keep packed material independent of humidity. A compacted racing line
    // over loose fill is different from damp crust exposed by a deep slide.
    public Vector4 contact_layers(double x, double z, double cut)
    {
        return soil.Layers(x, z, cut);
    }

    public double looseness(double x, double z)
    {
        return strata(x, z).X;
    }

    public Vector3 normal(double x, double z) => normal(x, z, .255);
    public Vector3 normal(double x, double z, double d)
    {
        return soil.Normal(x, z, d);
    }

    public int patch_bytes(Vector2I key)
    {
        return soil.PatchBytes(key);
    }

    public byte[] encoded_patch(Vector2I key)
    {
        return soil.EncodedPatch(key);
    }

    public static GArray images(byte[] raw)
    {
        return (GArray)SandSimulation.Images(raw);
    }

    public GArray read_patch(Vector2I key)
    {
        return (GArray)soil.ReadPatch(key);
    }

    // A direct image edit (camp import or network correction) takes ownership
    // back from the managed grid. The next solve reads the updated channels.
    public Image get_tile(Vector2I key) => get_tile(key, ALL_EDGES);
    public Image get_tile(Vector2I key, int edges)
    {
        return soil.GetTile(key, edges);
    }

    public Vector3 support(double x, double z)
    {
        return soil.Support(x, z);
    }

    public ImageTexture shadow_texture()
    {
        if (horizon == null)
        {
            byte[] bytes = FileAccess.GetFileAsBytes("res://assets/sand/horizon.bin");
            using var image = Image.CreateFromData(N, N, false, Image.Format.R8, bytes);
            horizon = ImageTexture.CreateFromImage(image);
        }
        return horizon;
    }

    public void wake(Vector2I key)
    {
        soil.Wake(key);
    }

    public void add(Vector2I key, double amount) => add(key, amount, 0.0);
    public void add(Vector2I key, double amount, double pressure) => add(key, amount, pressure, true);
    public void add(Vector2I key, double amount, double pressure, bool enqueue)
    {
        soil.Paint(key, amount, pressure, enqueue);
    }

    public void pour(Vector2 at, double amount) => pour(at, amount, false);
    public void pour(Vector2 at, double amount, bool lateral)
    {
        soil.Deposit(at, amount, lateral);
        soil.Flush();
    }

    public double _bed_height(Vector2I cell)
    {
        double x = cell.X * PITCH;
        double z = cell.Y * PITCH;
        return @base(x, z) + sheet(x, z).X;
    }

    public double rock(Vector2I cell)
    {
        return soil.Rock(cell);
    }

    public GArray pending_cells()
    {
        return (GArray)soil.Snapshot();
    }

    public void settle(double dt) => settle(dt, 88);
    public virtual void settle(double dt, int budget)
    {
        soil.Settle(dt, budget, storm, fronts, sky_offset, soil.WindSeed);
    }

    // Sweep between loaded contacts. A rolling wheel moves sand laterally. Under
    // power, shear scoops additional material out and throws it behind the tyre.
    public Vector3 imprint(Vector3 pos, Vector3 last, double width, double load_ratio, double slip, double dt) => imprint(pos, last, width, load_ratio, slip, dt, 0.0, .34, 0.0, Vector2.Up);
    public Vector3 imprint(Vector3 pos, Vector3 last, double width, double load_ratio, double slip, double dt, double rotation, double radius, double omega, Vector2 heading) => imprint(pos, last, width, load_ratio, slip, dt, rotation, radius, omega, heading, 0.0);
    public Vector3 imprint(Vector3 pos, Vector3 last, double width, double load_ratio, double slip, double dt, double rotation, double radius, double omega, Vector2 heading, double shear) => imprint(pos, last, width, load_ratio, slip, dt, rotation, radius, omega, heading, shear, 0.0);
    public Vector3 imprint(Vector3 pos, Vector3 last, double width, double load_ratio, double slip, double dt, double rotation, double radius, double omega, Vector2 heading, double shear, double lateral_slip) => imprint(pos, last, width, load_ratio, slip, dt, rotation, radius, omega, heading, shear, lateral_slip, .5);
    public Vector3 imprint(Vector3 pos, Vector3 last, double width, double load_ratio, double slip, double dt, double rotation, double radius, double omega, Vector2 heading, double shear, double lateral_slip, double loose) => imprint(pos, last, width, load_ratio, slip, dt, rotation, radius, omega, heading, shear, lateral_slip, loose, 0.0, 0.0, 0.0);
    public Vector3 imprint(Vector3 pos, Vector3 last, double width, double load_ratio, double slip, double dt, double rotation, double radius, double omega, Vector2 heading, double shear, double lateral_slip, double loose, double plunge, double caught, double sink) => imprint(pos, last, width, load_ratio, slip, dt, rotation, radius, omega, heading, shear, lateral_slip, loose, plunge, caught, sink, 0.0);
    public Vector3 imprint(Vector3 pos, Vector3 last, double width, double load_ratio, double slip, double dt, double rotation, double radius, double omega, Vector2 heading, double shear, double lateral_slip, double loose, double plunge, double caught, double sink, double drive_load) => imprint(pos, last, width, load_ratio, slip, dt, rotation, radius, omega, heading, shear, lateral_slip, loose, plunge, caught, sink, drive_load, 0);
    public Vector3 imprint(Vector3 pos, Vector3 last, double width, double load_ratio, double slip, double dt, double rotation, double radius, double omega, Vector2 heading, double shear, double lateral_slip, double loose, double plunge, double caught, double sink, double drive_load, int tread_type)
    {
        return soil.Imprint(pos, last, width, load_ratio, slip, dt, rotation, radius, omega, heading, shear, lateral_slip, loose, plunge, caught, sink, drive_load, tread_type);
    }
}
