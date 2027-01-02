using Godot;
using Slipcrest.Simulation.Weather;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

public partial class SandSimulation
{
    private const double Pitch = SoilGrid.Pitch;
    private TerrainField? _surface;
    private Runtime.Sand Owner => (Runtime.Sand)GodotObject.InstanceFromId(_owner)!;
    public void BindSurface(TerrainField? field) => _surface = field;

    internal TerrainField? Field => _surface;

    private World.Rubble? _rubble;
    /// <summary>What stands and lies on this ground, and what has moved since. A test lays
    /// out its own.</summary>
    internal World.Rubble? Rubble
    {
        get => _rubble ??= _surface == null ? null : new(this, World.Groundwork.Solids);
        set => _rubble = value;
    }

    private double BedAt(Vector2I cell) => Level(cell.X * Pitch, cell.Y * Pitch) - Drifted(cell);
    private double Drifted(Vector2I cell) => _surface == null ? 0 : Drifts.Height(cell.X * Pitch, cell.Y * Pitch, _surface.Lie);
    private Vector2 LayerAt(Vector2I cell) => Layering(cell.X * Pitch, cell.Y * Pitch).Layer;

    // How loose the undisturbed ground is, and where it turns firm and damp.
    private (double Loose, Vector2 Layer) Layering(double x, double z)
    {
        if (_surface == null)
        {
            double fresh = Owner._fresh(x, z);
            return (fresh, Owner.profile(x, z, fresh));
        }
        var bed = _surface.Read(x, z);
        return (bed.Loose, bed.Layer);
    }

    /// <summary>The surveyed bed without its finer relief. A height picks the
    /// floor of a passage under it, see TerrainField.Floor.</summary>
    internal double Base(double x, double z, double y = double.PositiveInfinity) =>
        _surface?.Floor(x, z, y) ?? Owner.@base(x, z);
    public double Pixel(Vector2I cell) => _grid.Height(cell);
    public double PackedCell(Vector2I cell) => _grid.Pressure(cell);
    public double Packed(double x, double z) => Sample(x, z, Channel.Pressure);
    public double BuriedFloor(double x, double z) => Sample(x, z, Channel.Buried);
    public double Offset(double x, double z, double y = double.PositiveInfinity) => Under(x, z, y) ? 0 : Sample(x, z);

    /// <summary>Whether something at this height is on the floor of a passage.</summary>
    internal bool Under(double x, double z, double y) => _surface != null && _surface.Under(x, z, y, out _);

    // A stream on the hill does not fill the passage below it.
    internal Wash Water(double x, double z, double bed) => _surface == null ? Owner.water(x, z, bed)
        : Under(x, z, bed) ? default : Terrain.Water.At(x, z, bed, Weather.Fallen(x, z) ? -Sample(x, z) : 0, SeaClock, Weather);
    internal double WaterLevel(double x, double z) => WaterLevel(x, z, Clock);
    internal double WaterLevel(double x, double z, double clock) => _surface != null
        ? Terrain.Water.Level(x, z, clock + SkyOffset)
        : Owner.water(x, z, -1000) is { Depth: > 0 } water ? water.Surface : double.NegativeInfinity;
    internal double WaterCalm(double x, double z) => _surface == null ? WaterLevel(x, z) : Terrain.Water.Calm(x, z, SeaClock);
    internal (Vector3 Motion, Vector3 Face) WaterSurface(double x, double z, in Wash wash) =>
        _surface == null ? (new(wash.Flow.X, 0, wash.Flow.Y), Owner.face(x, z)) : Terrain.Water.Surface(x, z, wash, SeaClock);

    internal Jet WaterJet(Vector3 at) => _surface == null ? default
        : Geyser.At(at, SeaClock) is { Share: > 0 } jet ? jet : Cataract.At(at, SeaClock);
    internal Lip WaterLip(double x, double z) => _surface == null ? default : Terrain.Water.Lip(x, z, SeaClock);

    // Whether water or mud can lie here at all, and whether rain has made it wet.
    private bool Soggy(double x, double z) => _surface == null || Island.Soggy(x, z);
    internal bool Damp(double x, double z) => Soggy(x, z) || Weather.Fallen(x, z);

    internal Wash Moist(double x, double z, double y = double.PositiveInfinity) => Damp(x, z) ? Water(x, z, Height(x, z, y)) : default;

    /// <summary>Millimetres of rain an hour that fall on something at this height.</summary>
    internal double Rainfall(double x, double z, double y = double.PositiveInfinity) =>
        Under(x, z, y) && World.Groundwork.Passage(x, z)!.Roofed(x, z) ? 0 : Weather.Rate(x, z);

    /// <summary>How wet rain has made the ground, from 0 to 1.</summary>
    internal double Rained(double x, double z) => _surface == null || !Weather.Fallen(x, z) ? 0
        : Shower.Wets(Weather.Kept(x, z, Island.Ground(x, z).Dries));

    /// <summary>The share of loose grains and of salt crust in the ground.</summary>
    internal double Cover(double x, double z) => _surface == null ? 1 : Island.Share(x, z, Soil.Sand);
    internal double Salt(double x, double z) => _surface == null ? 0 : Island.Share(x, z, Soil.Salt);

    /// <summary>Friction of the material against firm dry sand.</summary>
    internal double Grip(double x, double z, in Wash wash)
    {
        if (_surface == null) return 1 - wash.Slick;
        var soil = Island.Ground(x, z);
        // Gravity already uses up most of what holds a slip face together.
        double spent = soil.Drifts > .1 ? .46 * soil.Drifts * TerrainField.Slip(x, z) : 0;
        return soil.Grip * (1 - wash.Slick) * (1 - spent);
    }

    internal double SupportDepth(double x, double z, double offset) => _surface == null
        ? double.PositiveInfinity : Max(0, TerrainField.SedimentDepth(x, z) + offset);

    private enum Channel { Height, Pressure, Buried }
    private double Sample(double x, double z, Channel channel = Channel.Height)
    {
        double u = x / Pitch, v = z / Pitch;
        var cell = new Vector2I((int)Floor(u), (int)Floor(v));
        double Read(Vector2I c) => channel switch
        {
            Channel.Height => _grid.Height(c),
            Channel.Pressure => _grid.Pressure(c),
            _ => _grid.FloorDepth(c)
        };
        double f = u - cell.X;
        return Mix(Mix(Read(cell), Read(cell + Vector2I.Right), f),
            Mix(Read(cell + Vector2I.Down), Read(cell + Vector2I.One), f), v - cell.Y);
    }

    private double Level(double x, double z, double y = double.PositiveInfinity) => _surface == null
        ? Owner._base_level(x, z) : _surface.Under(x, z, y, out double floor) ? floor : _surface.Base(x, z) + _surface.Lift(x, z);

    public double Height(double x, double z, double y = double.PositiveInfinity) => Level(x, z, y) + Offset(x, z, y);

    public double TireHeight(double x, double z, double y = double.PositiveInfinity)
    {
        double center = Offset(x, z, y);
        double amount = Smooth(.008, .045, Abs(center));
        double level = Level(x, z, y) + center;
        if (amount == 0) return level;
        const double d = Pitch * .5;
        double patch = (Sample(x - d, z - d) + Sample(x + d, z - d) + Sample(x - d, z + d) + Sample(x + d, z + d)) * .25;
        return level + (patch - center) * amount;
    }

    public Vector3 Normal(double x, double z, double d = .255, double y = double.PositiveInfinity)
    {
        double brink = Brink(x, z, y);
        double At(double px, double pz) => Height(px, pz, y) is var level && level < brink - Ledge ? brink : level;
        return new Vector3((float)(At(x - d, z) - At(x + d, z)), (float)(2 * d), (float)(At(x, z - d) - At(x, z + d))).Normalized();
    }

    // A deck ends in the air. Whatever stands on its edge feels the planks that carry
    // it and not the ground far below.
    private const double Ledge = .35;
    private double Brink(double x, double z, double y) =>
        _surface != null && _surface.Under(x, z, y, out double floor) ? floor : double.NegativeInfinity;

    // The normal under a tire, and the undug surface as the tire feels it. It
    // bridges stones and ripples shorter than its own contact.
    internal Vector3 Footing(double x, double y, double z, out double level)
    {
        const double d = .255;
        double brink = Brink(x, z, y);
        (double Level, double Full) At(double px, double pz)
        {
            double bare = Level(px, pz, y);
            return bare < brink - Ledge ? (brink, brink) : (bare, bare + Offset(px, pz, y));
        }
        var (west, east, north, south) = (At(x - d, z), At(x + d, z), At(x, z - d), At(x, z + d));
        level = .2 * Level(x, z, y) + .2 * (west.Level + east.Level + north.Level + south.Level);
        return new Vector3((float)(west.Full - east.Full), (float)(2 * d), (float)(north.Full - south.Full)).Normalized();
    }

    public Vector3 Support(double x, double z, double y = double.PositiveInfinity)
    {
        const double d = .52;
        double brink = Brink(x, z, y);
        double At(double px, double pz) => Base(px, pz, y) is var level && level < brink - Ledge ? brink : level;
        return new Vector3((float)(At(x - d, z) - At(x + d, z)), (float)(2 * d), (float)(At(x, z - d) - At(x, z + d))).Normalized();
    }

    public Vector4 Layers(double x, double z, double cut) =>
        TireLayers(x, z, cut, Damp(x, z) ? Water(x, z, Level(x, z) + cut) : default);

    internal Vector4 TireLayers(double x, double z, double cut, Wash water)
    {
        var (fresh, layer) = Layering(x, z);
        var layers = Material(fresh, layer, cut, Sample(x, z, Channel.Buried), Sample(x, z, Channel.Pressure));
        if (water.Moisture <= 0) return layers;
        // Compaction persists below rewetted material. A berm is still
        // easier to cut than an undisturbed section of the same beach.
        double fill = Smooth(.008, .078, cut);
        double packed = Mix(.16, .55, fill) * (1 - .68 * layers.W);
        double clay = .94 * (1 - .32 * layers.W) * (1 - .17 * layers.Z);
        layers.X = (float)Mix(Mix(layers.X, packed, water.Beach), clay, water.Mud);
        layers.Y = (float)Max(layers.Y, Max(water.Mud, .9 * water.Beach));
        layers.Z = (float)Max(layers.Z, water.Beach * (1 - fill));
        return layers;
    }

    public static Vector4 Material(double fresh, Vector2 layer, double cut, double floor, double compact)
    {
        double cover = Smooth(.012, .079, cut + floor);
        double firm = Smooth(.50 * layer.X, 1.53 * layer.X, -cut) * (1 - cover);
        double wet = layer.Y * (.06 + .94 * Smooth(.72 * layer.X, layer.X + .30, -cut)) * (1 - .76 * cover);
        double loose = fresh * (1 - .38 * firm) * (1 - .15 * wet * firm);
        return new((float)(Mix(loose, 1, cover) * (1 - .82 * compact)), (float)wet, (float)firm, (float)compact);
    }
}
