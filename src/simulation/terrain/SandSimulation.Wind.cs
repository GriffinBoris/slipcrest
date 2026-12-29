using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

public partial class SandSimulation
{
    public static double FrontAge(double seconds, double offset, long seed) =>
        Mathf.PosMod(seconds + offset - 52 - seed % 69 + 340, 720.0) - 340;

    private static double Ramp(double t)
    {
        if (t > 16) return t - 8;
        if (t <= 0) return 0;
        double u = t / 16;
        return 16 * u * u * u * (1 - u * .5);
    }

    // XY accumulates wind displacement. ZW is its time derivative.
    public Vector4 Airflow(double t, bool storm, bool fronts, double offset, long seed)
    {
        var phase = _survey.Phase;
        double a = .74 * t + phase.X, b = 1.63 * t + phase.Y, c = .51 * t + phase.Y, d = 1.13 * t + phase.X;
        double speed = storm ? 13.8 : 4.1, pace = speed, extra = 0;
        if (fronts)
        {
            double age = FrontAge(t, offset, seed);
            pace += 10.3 * (Smooth(0, 16, age) - Smooth(0, 16, age - 48));
            double cycles = Floor((t + offset - 52 - seed % 69 + 340) / 720);
            extra = 10.3 * (cycles * 48 + Ramp(age) - Ramp(age - 48));
        }
        return new((float)(speed * t + extra + 2.6 * Sin(a) + .66 * Sin(b)), (float)(2.05 * Sin(c) + .45 * Sin(d)),
            (float)(pace + 1.924 * Cos(a) + 1.0758 * Cos(b)), (float)(1.0455 * Cos(c) + .5085 * Cos(d)));
    }

    // Only the resident schedule erodes. Never thaw an archive on behalf
    // of an observer or pull material across a missing tile boundary.
    private double Erode(Vector2I key, int row, int patches, Vector3 air)
    {
        double gust = Clamp(.28 + air.Length() * .174, .36, 1.57);
        double interval = Max(4, patches * (128.0 / 120));
        double rate = Min(.34, (1 - Exp(-interval / 72)) * gust * (1 + .28 * Smooth(4, 8, air.Length())));
        int dz = 2 + (int)Floor(gust * 2);
        int dx = (int)Round(dz * air.X / Max(.8, air.Z), MidpointRounding.AwayFromZero);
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
            if (donor.Y * Pitch < Coast.Blend || Flooded && Wash.Contains(donor.X * Pitch, donor.Y * Pitch))
            {
                var wet = Water(donor.X * Pitch, donor.Y * Pitch, Rock(donor) + Max(value, other));
                if (wet.Depth > 0) continue;
                shelter = .9 * wet.Moisture;
            }
            double crust = _grid.Pressure(donor);
            double cut = Max(value, other);
            double exposure = Smooth(.003, .086, cut);
            double lee = Smooth(.014, .16, -cut);
            double flux = delta * rate * (1 - .77 * crust) * (1 - shelter);
            flux *= (1 + .38 * exposure * Smooth(.45, 1.45, gust)) * (1 - .42 * lee);
            if (cut < -.019) flux *= 1 - .89 * Bond(value > other ? a : b, cut);
            flux = sign * Supply(donor, cut, Abs(flux));
            Transfer(a, -flux, enqueue: false);
            Transfer(b, flux, enqueue: false);
            moved += Abs(flux);
        }
        _grid.Flush();
        return moved * Pitch * Pitch;
    }
}
