using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Delivery;

public partial class DeliveryRoute
{
    private const int Side = 2048;
    private static readonly Vector2 Offset = new(-560, -368);
    private readonly float[] _distances = new float[3];
    private readonly Curve2D[] _path = new Curve2D[4];
    private ImageTexture? _texture;
    internal readonly byte[] RoadMap = new byte[Side * Side];
    public double main_length { get; private set; }
    public Godot.Collections.Array<Curve2D> legs { get; } = new();
    public ImageTexture? paper { get; private set; }

    public void Build(GArray knots, Vector2[] stops, int[] order, string[] messages)
    {
        _sites = stops;
        _plan = order;
        _messages = messages;
        for (int leg = 0; leg < _path.Length; leg++)
        {
            var points = knots[leg].AsGodotArray();
            var line = new Curve2D { BakeInterval = 2 };
            for (int i = 0; i < points.Count; i++)
            {
                var a = points[Max(i - 1, 0)].AsVector2();
                var b = points[i].AsVector2();
                var c = points[Min(i + 1, points.Count - 1)].AsVector2();
                var axis = a.DirectionTo(c) * .33f;
                line.AddPoint(b, -axis * b.DistanceTo(a), axis * b.DistanceTo(c));
            }
            _path[leg] = line;
            legs.Add(line);
            if (leg < _distances.Length)
            {
                _distances[leg] = (float)main_length;
                main_length += line.GetBakedLength();
            }
            var baked = line.GetBakedPoints();
            for (int j = 1; j < baked.Length; j++)
                Stamp((baked[j - 1] - Offset) * 2, (baked[j] - Offset) * 2);
        }
        reset();
    }

    // Render and wheel contact share this map. Clip once per segment and
    // keep rounding identical to the surveyed surface on older clients.
    private void Stamp(Vector2 a, Vector2 b)
    {
        var path = b - a;
        double square = Max(.00001, path.LengthSquared());
        int x0 = Max(0, (int)Floor(Min(a.X, b.X)) - 16), x1 = Min(Side - 1, (int)Ceiling(Max(a.X, b.X)) + 16);
        int y0 = Max(0, (int)Floor(Min(a.Y, b.Y)) - 16), y1 = Min(Side - 1, (int)Ceiling(Max(a.Y, b.Y)) + 16);
        for (int j = y0; j <= y1; j++)
        for (int i = x0; i <= x1; i++)
        {
            var v = new Vector2(i, j) - a;
            double d = (v - path * (float)Clamp(path.Dot(v) / square, 0, 1)).LengthSquared();
            if (d >= 256) continue;
            int slot = j * Side + i;
            byte grade = (byte)Round(255 * (1 - Sqrt(d) / 16), MidpointRounding.AwayFromZero);
            RoadMap[slot] = Max(RoadMap[slot], grade);
        }
    }

    public double track(double x, double z) => TerrainField.TrackMap(RoadMap, x, z);

    public Image RoadImage() => Image.CreateFromData(Side, Side, false, Image.Format.R8, RoadMap);

    public ImageTexture Texture()
    {
        if (_texture != null) return _texture;
        using var scan = RoadImage();
        scan.GenerateMipmaps();
        return _texture = ImageTexture.CreateFromImage(scan);
    }

    public Vector2 along(double distance)
    {
        distance = Mathf.PosMod(distance, main_length);
        int i = distance >= _distances[2] ? 2 : distance >= _distances[1] ? 1 : 0;
        return _path[i].SampleBaked((float)(distance - _distances[i]), true);
    }

    public Vector2 heading(double distance) => along(distance - 1.7).DirectionTo(along(distance + 1.7));

    public void Chart(SandSimulation sand)
    {
        if (paper != null) return;
        var low = new Color("26373b");
        var high = new Color("887259");
        using var map = Image.CreateEmpty(256, 256, false, Image.Format.Rgb8);
        for (int j = 0; j < 256; j++)
        for (int i = 0; i < 256; i++)
        {
            double x = i * 4 - 575, z = j * 4 - 337;
            double altitude = sand.Base(x, z), sun = sand.Base(x - 5, z - 4) - altitude;
            var ink = low.Lerp(high, (float)Clamp((altitude - 4) / 53, 0, 1));
            double band = Smooth(5.2, 6, Mathf.PosMod(altitude, 6.0));
            map.SetPixel(i, j, ink * (float)(.91 + .105 * Clamp(sun, -3, 3) + .19 * band));
        }
        paper = ImageTexture.CreateFromImage(map);
    }
}
