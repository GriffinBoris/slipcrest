using Slipcrest.Simulation.Terrain;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Simulation.Weather;

public readonly record struct Air(double Rate, double Cloud, double Gust, double Due)
{
    public double Distance => Due * StormFront.Speed;
}

public readonly record struct Lightning(double Time, double X, double Z);

/// <summary>Use the dust wall as a moving time origin. Even at opposite ends
/// of the island, the same gap separates dust and the first drops.</summary>
public static class Rain
{
    private const double Period = StormFront.Period;
    private static double Along(double x, double z) => -.357 * x + .934 * z;
    private static double Across(double x, double z) => .934 * x + .357 * z;

    // A random-access draw. Don't advance a generator when a rider joins.
    internal static double Draw(long seed, long cycle, int lane)
    {
        ulong n = (ulong)seed + (ulong)cycle * 0x9e3779b97f4a7c15UL + (ulong)lane * 0xd1b54a32d192ed03UL;
        n = (n ^ (n >> 30)) * 0xbf58476d1ce4e5b9UL;
        n = (n ^ (n >> 27)) * 0x94d049bb133111ebUL;
        return ((n ^ (n >> 31)) >> 11) * (1.0 / (1L << 53));
    }

    private static (long Cycle, double Age) Clock(double seconds, long seed)
    {
        var front = StormFront.At(seconds, seed);
        long cycle = (long)front.Passes;
        return front.Age < 0 ? (cycle - 1, front.Age + Period) : (cycle, front.Age);
    }

    // One thunderhead in a random one of each three passages. The other
    // cells range from narrow showers that miss a coast to broad drizzle.
    private static int ThunderSlot(long seed, long cycle)
    {
        long group = (long)Floor(cycle / 3.0);
        int index = (int)(6 * Draw(seed, group, 1));
        return index / 2 == cycle - 3 * group ? index % 2 : -1;
    }

    private readonly record struct Cell(double Start, double Duration, double Centre, double Width, double Peak)
    {
        public static Cell Make(long seed, long cycle, int slot)
        {
            bool thunder = slot == ThunderSlot(seed, cycle);
            double Pick(int lane) => Draw(seed, cycle, 10 + slot * 10 + lane);
            bool broad = thunder || slot == (int)(2 * Draw(seed, cycle, 2));
            return new(slot == 0 ? 155 + 85 * Pick(0) : 400 + 129 * Pick(0),
                thunder ? 87 + 20 * Pick(1) : 42 + 48 * Pick(1),
                (Pick(2) - .5) * (broad ? 1600 : 4300),
                broad ? 4500 : 900 + 1300 * Pick(3),
                thunder ? 116 + 44 * Pick(4) : 7 + 19 * Pick(4));
        }

        public Pulse At(double x, double z, double age)
        {
            double side = Abs(Across(x, z) - Centre) / Width;
            double strength = (1 - Smooth(.15, 1, side)) * (1 - Smooth(3100, 4300, Abs(Along(x, z))));
            return new(age - Start, Duration, Peak * strength);
        }
    }

    private readonly record struct Pulse(double Age, double Duration, double Peak)
    {
        public double Rate
        {
            get
            {
                double u = Clamp(Age / Duration, 0, 1);
                return Peak * 16 * u * u * (1 - u) * (1 - u);
            }
        }

        // Integrals of 16 u²(1-u)² and u times that profile.
        private static double Total(double u) => u * u * u * (1.0 / 3 + u * (-.5 + u / 5));
        private static double Moment(double u) => u * u * u * u * (.25 + u * (-.4 + u / 6));

        // Each drop drains uniformly over its lifetime. Only rain between
        // now - life and now contributes, including partially passed cells.
        public double Retained(double life)
        {
            if (Peak == 0 || Age <= 0 || Age >= Duration + life) return 0;
            double a = Max(0, (Age - life) / Duration), b = Min(1, Age / Duration);
            double amount = (1 - Age / life) * (Total(b) - Total(a)) +
                Duration / life * (Moment(b) - Moment(a));
            return Max(0, amount * 16 * Peak * Duration / 3600);
        }
    }

    /// <summary>Rain in mm/h, cloud fraction, signed wind addition along
    /// StormFront.Downwind in m/s and seconds until the leading edge.</summary>
    public static Air At(double x, double z, double seconds, long seed)
    {
        var (cycle, age) = Clock(seconds - Along(x, z) / StormFront.Speed, seed);
        double rate = 0, cloud = 0, gust = 0, due = double.PositiveInfinity;
        for (int i = 0; i < 4; ++i)
        {
            var p = Cell.Make(seed, cycle + i / 2, i % 2).At(x, z, age - i / 2 * Period);
            if (p.Peak == 0 || p.Age > p.Duration + 42) continue;
            if (p.Age <= p.Duration) due = Min(due, Max(0, -p.Age));
            if (p.Age > -60)
            {
                double tail = p.Age - p.Duration;
                rate += p.Rate;
                cloud = Max(cloud, Smooth(-60, 0, p.Age) * (1 - Smooth(0, 42, tail)) *
                    Min(1, .16 * p.Peak) * (.55 + .45 * Smooth(10, 90, p.Peak)));
                gust += Sqrt(p.Peak) * (.72 * Smooth(-28, -5, p.Age) * (1 - Smooth(-5, 25, p.Age))
                    - .18 * Smooth(-14, 2, tail) * (1 - Smooth(2, 40, tail)));
            }
            if (due < double.PositiveInfinity) break;
        }
        return new(rate, cloud, gust, due);
    }

    // All soil and channel kernels fit inside one period. At most the
    // preceding and current pair can still contribute.
    internal static double Stored(double x, double z, double seconds, long seed, double life, double rise = 0)
    {
        var (cycle, age) = Clock(seconds - Along(x, z) / StormFront.Speed, seed);
        double mm = 0;
        for (int i = 0; i < 4; ++i)
        {
            double local = age + i / 2 * Period;
            if (local > Period + life) continue;
            var p = Cell.Make(seed, cycle - i / 2, i % 2).At(x, z, local);
            // Subtracting two draining wedges leaves a triangular flood response.
            mm += rise == 0 ? p.Retained(life) : (p.Retained(life) - p.Retained(rise)) * life / (life - rise);
        }
        return Max(0, mm);
    }

    // Offshore swell leads the thunderhead. Its whole envelope fits between
    // successive dust walls, even for the earliest and latest storm slots.
    internal static double SwellAge(double seconds, long seed)
    {
        var (cycle, age) = Clock(seconds + 50, seed);
        int slot = ThunderSlot(seed, cycle);
        if (slot < 0) return double.PositiveInfinity;
        var cell = Cell.Make(seed, cycle, slot);
        return age - cell.Start - .5 * cell.Duration;
    }

    /// <summary>Next discharge strictly after this time, on the moving rain core.</summary>
    public static Lightning NextLightning(double seconds, long seed)
    {
        var (cycle, age) = Clock(seconds, seed);
        for (long k = cycle - 1; ; ++k)
        {
            int slot = ThunderSlot(seed, k);
            if (slot < 0) continue;
            var cell = Cell.Make(seed, k, slot);
            for (int i = 0; i < 5; ++i)
            {
                double along = -2300 + 1000 * i + 600 * Draw(seed, k, 30 + i);
                double across = cell.Centre + 1900 * (Draw(seed, k, 40 + i) - .5);
                double time = seconds - age + (k - cycle) * Period + cell.Start +
                    .5 * cell.Duration + along / StormFront.Speed;
                time = Round(time * 120) / 120;
                if (time > seconds) return new(time, -.357 * along + .934 * across, .934 * along + .357 * across);
            }
        }
    }
}
