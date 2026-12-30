using Godot;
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

    private double BedAt(Vector2I cell)
    {
        if (_surface == null) return Owner._bed_height(cell);
        double x = cell.X * Pitch, z = cell.Y * Pitch;
        return _surface.Base(x, z) + _surface.Surface(x, z).X;
    }

    private Vector2 LayerAt(Vector2I cell)
    {
        if (_surface == null) return Owner._bed_profile(cell);
        double x = cell.X * Pitch, z = cell.Y * Pitch;
        return _surface.Profile(x, z, _surface.Loose(x, z, _surface.Surface(x, z).Y));
    }

    internal double Base(double x, double z) => _surface?.Base(x, z) ?? Owner.@base(x, z);
    public double Pixel(Vector2I cell) => _grid.Height(cell);
    public double PackedCell(Vector2I cell) => _grid.Pressure(cell);
    public double Packed(double x, double z) => Sample(x, z, Channel.Pressure);
    public double BuriedFloor(double x, double z) => Sample(x, z, Channel.Buried);
    public double Offset(double x, double z) => Sample(x, z);
    internal bool Coastal => _surface != null;

    internal Wash Water(double x, double z, double bed) =>
        z < Coast.Blend && _surface != null ? Coast.Water(x, z, bed, bed < 1.85 ? Sample(x, z) : 0, SeaClock) :
        Flooded ? Wash.Sample(x, z, bed) : default;

    // Whether water or mud can lie here at all.
    private bool Soggy(double x, double z) =>
        z < Coast.Blend ? _surface != null : Flooded && Wash.Contains(x, z);

    internal Wash Moist(double x, double z) => Soggy(x, z) ? Water(x, z, Height(x, z)) : default;

    internal double Cover(double x, double z) => _survey.Cover(x, z);
    internal static double Salt(double x, double z) => TerrainField.Playa(x, z);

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

    private double Level(double x, double z) => _surface == null
        ? Owner._base_level(x, z) : _surface.Base(x, z) + _surface.Surface(x, z).X;

    public double Height(double x, double z) => Level(x, z) + Sample(x, z);

    public double TireHeight(double x, double z)
    {
        double center = Sample(x, z);
        double amount = Smooth(.008, .045, Abs(center));
        double level = Level(x, z) + center;
        if (amount == 0) return level;
        const double d = Pitch * .5;
        double patch = (Sample(x - d, z - d) + Sample(x + d, z - d) + Sample(x - d, z + d) + Sample(x + d, z + d)) * .25;
        return level + (patch - center) * amount;
    }

    public Vector3 Normal(double x, double z, double d = .255) =>
        new Vector3((float)(Height(x - d, z) - Height(x + d, z)), (float)(2 * d), (float)(Height(x, z - d) - Height(x, z + d))).Normalized();

    // The normal under a tire, and the undug surface as the tire feels it. It
    // bridges stones and ripples shorter than its own contact.
    internal Vector3 Footing(double x, double z, out double level)
    {
        const double d = .255;
        double west = Level(x - d, z), east = Level(x + d, z), north = Level(x, z - d), south = Level(x, z + d);
        level = .2 * Level(x, z) + .2 * (west + east + north + south);
        return new Vector3((float)(west + Sample(x - d, z) - east - Sample(x + d, z)), (float)(2 * d),
            (float)(north + Sample(x, z - d) - south - Sample(x, z + d))).Normalized();
    }

    public Vector3 Support(double x, double z)
    {
        const double d = .52;
        return new Vector3((float)(Base(x - d, z) - Base(x + d, z)), (float)(2 * d),
            (float)(Base(x, z - d) - Base(x, z + d))).Normalized();
    }

    public Vector4 Layers(double x, double z, double cut) =>
        TireLayers(x, z, cut, z < Coast.Blend && _surface != null ? Water(x, z, Level(x, z) + cut) : default);

    internal Vector4 TireLayers(double x, double z, double cut, Wash water)
    {
        double fresh = _surface == null ? Owner._fresh(x, z) : _surface.Loose(x, z, _surface.Surface(x, z).Y);
        var layer = _surface?.Profile(x, z, fresh) ?? Owner.profile(x, z, fresh);
        var layers = Material(fresh, layer, cut, Sample(x, z, Channel.Buried), Sample(x, z, Channel.Pressure));
        if (z < Coast.Blend && water.Moisture > 0)
        {
            // Compaction persists below rewetted material. A berm is still
            // easier to cut than an undisturbed section of the same beach.
            double fill = Smooth(.008, .078, cut);
            double packed = Mix(.16, .55, fill) * (1 - .68 * layers.W);
            double peat = .94 * (1 - .32 * layers.W) * (1 - .17 * layers.Z);
            layers.X = (float)Mix(Mix(layers.X, packed, water.Beach), peat, water.Mud);
            layers.Y = (float)Max(layers.Y, Max(water.Mud, .9 * water.Beach));
            layers.Z = (float)Max(layers.Z, water.Beach * (1 - fill));
        }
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
