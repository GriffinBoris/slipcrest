using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

public partial class SandSimulation
{
    // The steady wind and its lulls. XY accumulates displacement along and across
    // the wind. ZW is its time derivative.
    public static Vector4 Airflow(double t, bool storm)
    {
        double a = .74 * t, b = 1.63 * t, c = .51 * t, d = 1.13 * t;
        double speed = storm ? 13.8 : 4.1;
        return new((float)(speed * t + 2.6 * Sin(a) + .66 * Sin(b)), (float)(2.05 * Sin(c) + .45 * Sin(d)),
            (float)(speed + 1.924 * Cos(a) + 1.0758 * Cos(b)), (float)(1.0455 * Cos(c) + .5085 * Cos(d)));
    }

    // Grains creep below the entrainment threshold, then saltation grows with the
    // excess shear stress.
    private static double Transport(double speed) => speed * (.000004 + .000011 * Max(0, speed * speed - 64));

    // Sample the same upwind rise and crest curvature as blowing_sand.
    private double Exposure(Vector2I key)
    {
        double x = (key.X + .5) * Side * Pitch, z = (key.Y + .5) * Side * Pitch;
        const double dx = StormFront.X * 8, dz = StormFront.Z * 8;
        double h = Base(x, z), rise = h - Base(x - dx, z - dz);
        double fall = h - Base(x + dx, z + dz);
        return (1 + .65 * Smooth(.15, 2.4, rise + fall)) * (1 - .82 * Smooth(.4, 2.5, -rise));
    }

    // Only the resident schedule erodes. Never thaw an archive on behalf
    // of an observer or pull material across a missing tile boundary.
    private double Erode(Patch patch, int row, int patches)
    {
        var key = patch.Key;
        // A visit answers for all the wind since the last one, so a storm that
        // crossed between two visits still moves its share.
        double interval = Max(4, patches * (128.0 / 120));
        double speed = Air.Length();
        var center = new Vector3((float)((key.X + .5) * Side * Pitch), 0, (float)((key.Y + .5) * Side * Pitch));
        // Wet sand does not fly. Showers are so wide that one spot answers for a whole patch.
        double flies = patch.Exposure * (1 - Smooth(.05, .4, Rained(center.X, center.Z)));
        if (flies <= 0) return 0;
        var (blown, way) = FrontsEnabled ? StormFront.Gale(SeaClock, WindSeed, center, interval) : default;
        double moved = Hop(patch, row, Air, 0, Min(.34, 1 - Exp(-flies * Transport(speed) * (interval - blown))));
        if (blown > .01)
        {
            var air = Air + way * (float)StormFront.Force;
            double load = flies * Transport(air.Length()) * blown;
            // Eddies throw the grains to both sides, so ruts that lie along the
            // wind fill as well. Strong wind takes several short hops.
            int hops = Clamp((int)Ceiling(load / .4), 1, 8);
            for (int i = 0; i < hops; ++i)
                moved += Hop(patch, row, air, (i + (row & 1)) % 3 - 1, Min(.34, 1 - Exp(-load / hops)));
        }
        _grid.Flush();
        return moved * Pitch * Pitch;
    }

    private double Hop(Patch patch, int row, Vector3 air, int side, double rate)
    {
        var key = patch.Key;
        double gust = Clamp(.28 + air.Length() * .174, .36, 1.57);
        // A hop of a few cells down the wind, or to one side of it.
        double reach = 2 + Floor(gust * 2), speed = Max(.01, air.Length());
        int dx = (int)Round(reach * (air.X + side * air.Z) / speed, MidpointRounding.AwayFromZero);
        int dz = (int)Round(reach * (air.Z - side * air.X) / speed, MidpointRounding.AwayFromZero);
        double moved = 0;
        var origin = key * SoilGrid.Side;
        for (int i = 0; i < SoilGrid.Side; ++i)
        {
            var a = origin + new Vector2I(i, (row + i * 47) & 127);
            double value = _grid.Height(a);
            if (Abs(value) < .00025) continue;
            int sign = Sign(value);
            var b = a + new Vector2I(sign * dx, sign * dz);
            var neighbour = new Vector2I(b.X >> 7, b.Y >> 7);
            if (neighbour != key && !_resident.ContainsKey(neighbour)) continue;
            double other = _grid.Height(b), delta = value - other;
            if (delta * sign < .0002) continue;
            // The water column shields submerged sediment from air shear.
            // A wet exposed lip resists entrainment but can still collect sand.
            var donor = value > 0 ? a : b;
            double shelter = 0;
            if (Soggy(donor.X * Pitch, donor.Y * Pitch))
            {
                var wet = Water(donor.X * Pitch, donor.Y * Pitch, Rock(donor) + Max(value, other));
                if (wet.Depth > 0 || wet.Beach > .5) continue;
                shelter = .9 * wet.Moisture;
            }
            double crust = _grid.Pressure(donor);
            double cut = Max(value, other);
            double exposure = Smooth(.003, .086, cut);
            double lee = Smooth(.014, .16, -cut);
            double flux = delta * rate * (1 - .77 * crust) * (1 - shelter);
            flux *= (1 + .38 * exposure * Smooth(.45, 1.45, gust)) * (1 - .42 * lee);
            if (cut < -.019) flux *= 1 - .89 * Bond(donor, cut);
            flux = sign * Supply(donor, cut, Abs(flux));
            if (!Move(a, b, flux, true)) continue;
            moved += Abs(flux);
        }
        return moved;
    }
}
