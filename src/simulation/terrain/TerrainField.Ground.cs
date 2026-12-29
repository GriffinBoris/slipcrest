using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

// The east park, launch ramp and surveyed tracks must also match the vertex
// shader. Keep their geometry independent of the renderer and camera settings.
public partial class TerrainField
{
    private const int Side = 2048;
    private static readonly Lazy<byte[]> Park = new(() => Read("park", Side * Side * 2));
    private static readonly Vector2 Garage = new(-214, -238), Mine = new(338, 370), Jumps = new(-484, 390);
    private byte[] _roads = [];

    public void Survey(Slipcrest.Delivery.DeliveryRoute? route)
    {
        _roads = route?.RoadMap ?? [];
        _surveyed = route != null;
    }

    public static double ParkFloor(double x, double z) => SurveyHeight(Park.Value, x - 11264, z + 1024) - 128;

    internal double Track(double x, double z) => Max(1 - Trail(x, z) / 8, _surveyed ? TrackMap(_roads, x, z) : 0);

    internal static double TrackMap(byte[] map, double x, double z)
    {
        double u = (x + 560) * 2, v = (z + 368) * 2;
        if (u < 0 || v < 0 || u >= Side - 1 || v >= Side - 1) return 0;
        int i = (int)v * Side + (int)u;
        double f = u - (int)u;
        return Mix(Mix(map[i], map[i + 1], f), Mix(map[i + Side], map[i + Side + 1], f), v - (int)v) / 255;
    }

    public static double Ground(double x, double z)
    {
        if (x is >= -283 and <= -145 && z is >= -307 and <= -169)
            return 1 - Smooth(39, 69, new Vector2((float)x, (float)z).DistanceTo(Garage));
        if (x is >= 269 and <= 407 && z is >= 301 and <= 439)
            return .79 * (1 - Smooth(36, 69, new Vector2((float)x, (float)z).DistanceTo(Mine)));
        return 0;
    }

    private double District(Vector2 p, double h)
    {
        var center = p.X < 0 ? Garage : Mine;
        double d = p.DistanceSquaredTo(center);
        if (d < 7744) return Mix(Dunes(center.X, center.Y), h, Smooth(43, 88, Sqrt(d)));
        var off = p - Jumps;
        if (Abs(off.X) >= 52 || off.Y is <= -30 or >= 420) return h;
        double lane = (1 - Smooth(11, 52, Abs(off.X))) * Smooth(-30, 12, off.Y) * (1 - Smooth(365, 420, off.Y));
        int section = Clamp((int)Floor((off.Y - 18.0) / 57), 0, 5);
        double t = off.Y - 18.0 - section * 57;
        double lip = Smooth(0, 16, t) * (1 - Smooth(16, 27, t));
        double landing = Smooth(27, 38, t) * (1 - Smooth(38, 56, t));
        return Mix(h, Dunes(Jumps.X, Jumps.Y) + (lip + .67 * landing) * (2.9 + .34 * section), lane);
    }

    private static double Radius(Vector2 v) => new Vector2(v.X, Max(0, Abs(v.Y) - 80)).Length();
    internal static readonly Vector2 Center = new(149, -123);
    public static double Prepared(Vector2 p) => 1 - Smooth(9.5, 15, Abs(Radius(p - Center) - 42));

    public static double Basin(Vector2 p, double h)
    {
        var v = p - Center;
        double radius = Radius(v);
        if (radius >= 94) return h;
        double lane = radius - 42, y = v.Y;
        double camber = Smooth(-5, 13, lane) * (.32 + 3.14 * Smooth(59, 93, Abs(y)));
        double track = 1 - Smooth(10.5, 18, Abs(lane));
        double lip;
        if (v.X > 0)
        {
            lip = 2.64 * Smooth(-24, -10, y) * (1 - Smooth(2, 21, y));
            lip += 1.57 * Smooth(24, 34, y) * (1 - Smooth(37, 51, y));
        }
        else
        {
            double bump = .5 + .5 * Cos((y - 53) * (Tau / 10.5));
            lip = .42 * bump * Smooth(-16, -4, y) * (1 - Smooth(49, 60, y));
            lip += 1.82 * Smooth(-67, -50, y) * (1 - Smooth(-41, -24, y));
        }
        return Mix(15.4 + y * .013 + v.X * .008 + track * (lip + camber), h, Smooth(55, 94, radius));
    }

    public double Base(double x, double z)
    {
        if (z < Coast.Start)
        {
            double shore = Coast.Height(x, z);
            return z <= Coast.Blend ? shore : Mix(shore, Dunes(x, z), Smooth(Coast.Blend, Coast.Start, z));
        }
        if (x is > 11266 and < 13310 && Abs(z) < 1022)
        {
            double edge = Edge(x, z);
            if (edge < 1) return edge <= 0 ? ParkFloor(x, z) : Mix(ParkFloor(x, z), Dunes(x, z), edge);
        }
        double h = Dunes(x, z) + ReliefChange(x, z);
        if (_surveyed && Abs(x - 149) < 94 && Abs(z + 123) < 174) return Basin(new((float)x, (float)z), h);
        if (Abs(x) < 12 && z is > 30 and < 65)
            return h + .55 * Smooth(30, 42, z) * (1 - Smooth(53, 65, z)) * (1 - Smooth(4, 12, Abs(x)));
        if (x is >= -536 and <= 426 && z is >= -326 and <= 810 && (x < -120 || x > 249))
            return District(new((float)x, (float)z), h);
        return h;
    }

    public Vector2 Surface(double x, double z)
    {
        var natural = Sheet(x, z);
        var strata = Sundial(x, z);
        double pad = Ground(x, z), road = Max(pad, .95 * strata.X), press = 0, mx = 0;
        double d = Min(8, 12 * (1 - strata.Y));
        if (_surveyed)
        {
            d = Min(d, 8 * (1 - TrackMap(_roads, x, z)));
            if (Abs(x - 149) < 58 && Abs(z + 123) < 138)
            {
                mx = Prepared(new((float)x, (float)z));
                road = Max(road, .52 * mx);
            }
        }
        if (d < 5.4)
        {
            road = Max(road, .82 * (1 - Smooth(2.8, 5.4, d)));
            press = (1 - Smooth(.08, .49, Abs(d - 1.12))) * .035;
        }
        double top = natural.X * (1 - .94 * road) - press;
        double salt = Playa(x, z);
        if (pad > 0 || d < 5.4 || mx > 0 || salt > 0)
            top += Lift(x, z, d, pad, mx, salt);
        return new((float)top, (float)Mix(natural.Y, .08, road));
    }

    public double Loose(double x, double z, double softness) => Loose(x, z, softness, true);

    internal double Loose(double x, double z, double softness, bool natural)
    {
        double zone = Drift(x, z);
        // A supplied surface owns its own grade. Only a wheel using the
        // natural survey can cross a gravel seam in Launch Valley.
        var strata = natural ? Sundial(x, z) : default;
        double firm = Max(Ground(x, z), Max(strata.X, .79 * (1 - Smooth(2.8, 5.4, 12 * (1 - strata.Y)))));
        double sand = Mix(Mix(softness, zone > 0 ? .995 : .08, .69 * Abs(zone)), .08, firm);
        if (!natural || z >= Coast.Blend) return sand;
        var type = Coast.Sample(x, z).X;
        return Mix(Mix(sand, .055, Smooth(.025, .83, -type)), .59, Smooth(.12, .82, type));
    }
}
