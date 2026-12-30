using Slipcrest.Simulation.Terrain;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Simulation.Weather;

public readonly record struct Air(double Rate, double Cloud, double Gust, double Due)
{
    public double Distance => Due * StormFront.Speed;
}

public readonly record struct Lightning(double Time, double X, double Z);

/// <summary>Showers trail every dust storm along its own path, at least 95 s behind
/// its wall, so dust and rain never share ground. None fall where the next storm
/// will pass: it lifts its dust from dry sand.</summary>
public static class Rain
{
    // Seconds behind the wall by which every shower is over, and the longest a line
    // across the path can take from where a storm forms to the far end of the island.
    private const double Last = 522, Cross = 440;

    // A random-access draw. Don't advance a generator when a rider joins.
    internal static double Draw(long seed, long pass, int lane)
    {
        ulong n = (ulong)seed + (ulong)pass * 0x9e3779b97f4a7c15UL + (ulong)lane * 0xd1b54a32d192ed03UL;
        n = (n ^ (n >> 30)) * 0xbf58476d1ce4e5b9UL;
        n = (n ^ (n >> 27)) * 0x94d049bb133111ebUL;
        return ((n ^ (n >> 31)) >> 11) * (1.0 / (1L << 53));
    }

    /// <summary>One dust storm and the one after it, seen from a point.</summary>
    private readonly record struct Trail(long Pass, StormFront Storm, double Along, double Across, double Dry)
    {
        public static Trail Make(long seed, long pass, double x, double z)
        {
            var storm = StormFront.Make((int)pass, seed);
            return new(pass, storm, x * storm.Path.X + z * storm.Path.Z, x * storm.Path.Z - z * storm.Path.X,
                1 - StormFront.Make((int)pass + 1, seed).Reach(x, z));
        }

        // Seconds since the line of its wall went by.
        public double Age(double seconds) => seconds - Storm.Start - (Along - Storm.Birth) / StormFront.Speed;

        public Pulse Shower(long seed, int slot, double seconds) =>
            Cell.Make(seed, Pass, slot).At(Along, Across, Age(seconds), Dry);
    }

    // One thunderhead behind the first or second of each three storms, so that two
    // never come in a row. The other cells range from narrow showers that miss a
    // coast to broad drizzle.
    private static int ThunderSlot(long seed, long pass)
    {
        long group = (long)Floor(pass / 3.0);
        int index = (int)(4 * Draw(seed, group, 1));
        return index / 2 == pass - 3 * group ? index % 2 : -1;
    }

    private readonly record struct Cell(double Start, double Duration, double Centre, double Width, double Peak)
    {
        public static Cell Make(long seed, long pass, int slot)
        {
            bool thunder = slot == ThunderSlot(seed, pass);
            double Pick(int lane) => Draw(seed, pass, 10 + slot * 10 + lane);
            bool broad = thunder || slot == (int)(2 * Draw(seed, pass, 2));
            return new(slot == 0 ? 95 + 60 * Pick(0) : 335 + 80 * Pick(0),
                thunder ? 87 + 20 * Pick(1) : 42 + 48 * Pick(1),
                (Pick(2) - .5) * (broad ? 1600 : 4300),
                broad ? 4500 : 900 + 1300 * Pick(3),
                thunder ? 116 + 44 * Pick(4) : 7 + 19 * Pick(4));
        }

        public Pulse At(double along, double across, double age, double dry)
        {
            double side = Abs(across - Centre) / Width;
            double strength = dry * (1 - Smooth(.15, 1, side)) * (1 - Smooth(3100, 4300, Abs(along)));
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
        double rate = 0, cloud = 0, gust = 0, lull = 0, due = double.PositiveInfinity;
        long first = StormFront.PassAt(seconds - Last - Cross, seed);
        var trail = Trail.Make(seed, first, x, z);
        for (int i = 0; i < 10; ++i)
        {
            if (i > 0 && i % 2 == 0) trail = Trail.Make(seed, first + i / 2, x, z);
            var p = trail.Shower(seed, i % 2, seconds);
            if (p.Peak == 0 || p.Age > p.Duration + 42) continue;
            if (p.Age <= p.Duration) due = Min(due, Max(0, -p.Age));
            if (p.Age > -60)
            {
                double tail = p.Age - p.Duration;
                rate += p.Rate;
                cloud = Max(cloud, Smooth(-60, 0, p.Age) * (1 - Smooth(0, 42, tail)) *
                    Min(1, .16 * p.Peak) * (.55 + .45 * Smooth(10, 90, p.Peak)));
                gust = Max(gust, .72 * Sqrt(p.Peak) * Smooth(-28, -5, p.Age) * (1 - Smooth(-5, 25, p.Age)));
                lull = Max(lull, .18 * Sqrt(p.Peak) * Smooth(-14, 2, tail) * (1 - Smooth(2, 40, tail)));
            }
        }
        return new(rate, cloud, gust - lull, due);
    }

    // Every storm whose showers can still be in the ground.
    internal static double Stored(double x, double z, double seconds, long seed, double life, double rise = 0)
    {
        double mm = 0;
        long last = StormFront.PassAt(seconds + Cross, seed);
        for (long pass = StormFront.PassAt(seconds - Last - Cross - life, seed); pass <= last; ++pass)
        {
            var trail = Trail.Make(seed, pass, x, z);
            if (trail.Dry == 0 || trail.Age(seconds) is <= 0 or > 2000) continue;
            for (int slot = 0; slot < 2; ++slot)
            {
                var p = trail.Shower(seed, slot, seconds);
                // Subtracting two draining wedges leaves a triangular flood response.
                mm += rise == 0 ? p.Retained(life) : (p.Retained(life) - p.Retained(rise)) * life / (life - rise);
            }
        }
        return Max(0, mm);
    }

    // Offshore swell leads the thunderhead by 50 s. At least one storm without
    // thunder lies between two, so their swells never meet.
    internal static double SwellAge(double seconds, long seed)
    {
        double nearest = double.PositiveInfinity;
        long pass = StormFront.PassAt(seconds, seed);
        for (long k = pass - 2; k <= pass + 1; ++k)
        {
            int slot = ThunderSlot(seed, k);
            if (slot < 0) continue;
            var cell = Cell.Make(seed, k, slot);
            double age = Trail.Make(seed, k, 0, 0).Age(seconds + 50) - cell.Start - .5 * cell.Duration;
            if (Abs(age) < Abs(nearest)) nearest = age;
        }
        return nearest;
    }

    /// <summary>Next discharge strictly after this time, on the moving rain core.</summary>
    public static Lightning NextLightning(double seconds, long seed)
    {
        var next = new Lightning(double.PositiveInfinity, 0, 0);
        for (long k = StormFront.PassAt(seconds - Last - Cross, seed); ; ++k)
        {
            var storm = StormFront.Make((int)k, seed);
            // No later storm can strike before this one.
            if (storm.Start - Cross > next.Time) return next;
            int slot = ThunderSlot(seed, k);
            if (slot < 0) continue;
            var cell = Cell.Make(seed, k, slot);
            for (int i = 0; i < 5; ++i)
            {
                double along = -2300 + 1000 * i + 600 * Draw(seed, k, 30 + i);
                double across = cell.Centre + 1900 * (Draw(seed, k, 40 + i) - .5);
                double time = storm.Start + cell.Start + .5 * cell.Duration + (along - storm.Birth) / StormFront.Speed;
                time = Round(time * 120) / 120;
                if (time <= seconds || time >= next.Time) continue;
                double x = storm.Path.X * along + storm.Path.Z * across, z = storm.Path.Z * along - storm.Path.X * across;
                if (At(x, z, time, seed).Rate > 70) next = new(time, x, z);
            }
        }
    }
}
