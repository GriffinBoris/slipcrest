using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Weather;
using System.Diagnostics;
using static System.Math;
using static Slipcrest.Simulation.MathEx;
using File = System.IO.File;

namespace Slipcrest.Tests;

public partial class WeatherFixture : RefCounted
{
    private int _checks, _failures;
    private readonly Rain _rain = new(), _later = new();

    private void Expect(bool ok, string message)
    {
        ++_checks;
        if (ok) return;
        if (++_failures <= 12) GD.PrintErr("FAIL ", message);
    }

    public int Check()
    {
        Integration();
        Showers();
        Frequency();
        Monsoon();
        Strikes();
        Survey();
        Costs();
        GD.Print($"Island weather: {_checks} checks, {_failures} failures");
        return _failures == 0 ? 0 : 1;
    }

    private Rain At(double seconds, long seed = 0, bool monsoon = false)
    {
        _rain.Gather(seconds, seed, !monsoon, monsoon);
        return _rain;
    }

    public void Timeline(long seed)
    {
        for (int pass = 1; pass <= 8; pass++)
            if (Shower.Behind(pass, seed) is { Peak: > 0 } s)
                GD.Print($"{(s.Thunder ? "Thunderstorm" : "Light shower")} over the middle of the island at {s.Start + s.Long / 2:0} s, goes {s.X:F2},{s.Z:F2}, {s.Centre:0} m beside it, {2 * s.Wide:0} m wide, {s.Peak:0} mm/h, in its middle "
                    + string.Join(", ", new[] { -3000, -2000, -1000, 0, 1000, 2000, 3000 }.Select(a => $"{s.Strength(a * s.X + s.Centre * s.Z, a * s.Z - s.Centre * s.X):0}")));
        GD.Print($"Seed {seed}. Rain in mm/h, then how wet sand, rock and clay are, at Kite Field and in the Painted Slots");
        for (int t = 0; t <= 3600; t += 15)
        {
            var rain = At(t, seed);
            string line = $"  {t / 60:00}:{t % 60:00}";
            foreach (var (x, z) in new[] { (60.0, 670.0), (100.0, 1500.0) })
            {
                double Wet(Soil soil) => Shower.Wets(rain.Kept(x, z, Mixture.Of(soil).Dries));
                line += $"{rain.Rate(x, z),8:F1} {Wet(Soil.Sand),6:P0} {Wet(Soil.Sandstone),6:P0} {Wet(Soil.Mud),6:P0}";
            }
            var bolt = rain.Struck;
            GD.Print(line + (bolt.Time > t - 15 ? $"   lightning at {bolt.X:0},{bolt.Z:0} in second {bolt.Time:0.00}" : ""));
        }
    }

    // The heaviest shower of a ride and the middle of its ground.
    private static (Shower Shower, double X, double Z, double Begins) Heaviest(long seed)
    {
        for (int pass = 1; ; pass++)
        {
            var shower = Shower.Behind(pass, seed);
            if (!shower.Thunder) continue;
            double best = 0, x = 0, z = 0;
            for (int i = -20; i <= 20; i++)
                for (int j = -20; j <= 20; j++)
                    if (shower.Strength(100 * i, 100 * j) is var strong && strong > best) (best, x, z) = (strong, 100 * i, 100 * j);
            if (best > 60) return (shower, x, z, -shower.Age(x, z, 0));
        }
    }

    private void Integration()
    {
        // Add up every drop with what is left of it.
        const double dt = .05;
        double worst = 0;
        foreach (long seed in new long[] { 1, 2, 3 })
        {
            var (shower, x, z, begins) = Heaviest(seed);
            foreach (double after in new[] { -5, 20, 70, 130, 260, 430, 600 })
                foreach (double life in new double[] { 110, 300, 420 })
                {
                    double sum = 0, now = begins + after;
                    for (double age = dt / 2; age < life; age += dt)
                        sum += At(now - age, seed).Rate(x, z) * (1 - age / life) * (1 - age / life) * dt / 3600;
                    worst = Max(worst, Abs(sum - At(now, seed).Kept(x, z, life)));
                }
        }
        GD.Print($"  Worst error of the water in the ground {worst:G3} mm");
        Expect(worst < .00001, "closed form agrees with the sum of all drops");
    }

    private void Showers()
    {
        bool apart = true, dry = true, bounded = true, smooth = true, dries = true;
        foreach (long seed in new long[] { 0, 1, 231, 90210 })
            for (int i = 0; i < 36000; ++i)
            {
                double t = .4 * i + .125, x = i * 713 % 6000 - 3000, z = i * 1237 % 6000 - 3000;
                double life = Mixture.Of((Soil)(i % 8)).Dries;
                var rain = At(t, seed);
                double rate = rain.Rate(x, z), kept = rain.Kept(x, z, life);
                _later.Gather(t + 1 / 120.0, seed, true, false);
                var dust = StormFront.At(t, seed);
                var p = new Vector3((float)x, 0, (float)z);
                apart &= rate == 0 || dust.Veil(p) == 0 && dust.Gust(p) == 0;
                dry &= kept < .002 || StormFront.At(t, seed).Veil(p) < .05;
                bounded &= rate is >= 0 and <= 170 && kept is >= 0 and < 4 && (kept == 0 || rain.Fallen(x, z));
                smooth &= Abs(rate - _later.Rate(x + .2, z - .2)) < .2
                    && Abs(Shower.Wets(kept) - Shower.Wets(_later.Kept(x + .2, z - .2, life))) < .004;
            }
        Expect(apart, "dust and rain never share ground");
        Expect(dry, "a storm finds dry sand");
        Expect(bounded && smooth, "rain and wet ground are bounded and never jump from tick to tick");

        var (shower, px, pz, begins) = Heaviest(1);
        double Wet(Soil soil, double after) => Shower.Wets(At(begins + shower.Long + after, 1).Kept(px, pz, Mixture.Of(soil).Dries));
        foreach (Soil soil in Enum.GetValues<Soil>())
        {
            GD.Print($"  {soil,-10}" + string.Concat(Enumerable.Range(0, 11).Select(i => $"{Wet(soil, 45 * i),6:P0}")) + "  wet, every 45 s from the last drop on");
            dries &= Wet(soil, 0) > .97 && Wet(soil, .4 * Mixture.Of(soil).Dries) > .5 && Wet(soil, Mixture.Of(soil).Dries) < .001;
            for (double t = 1; t < 450; t++) dries &= Wet(soil, t) <= Wet(soil, t - 1);
        }
        Expect(dries, "every soil is soaked at the end of a thunderstorm and dries steadily");
        Expect(Wet(Soil.Lava, 130) < .01 && Wet(Soil.Sandstone, 170) < .05 && Wet(Soil.Sand, 140) > .7 && Wet(Soil.Sand, 270) < .1 && Wet(Soil.Mud, 250) > .5,
            "rock dries before sand and sand before clay");

        // Whoever asks out of order finds the same.
        double first = At(begins + 50, 1).Rate(px, pz);
        for (int i = 40; i >= 0; --i) At(begins - 2000 + i * 90, 1);
        Expect(first == At(begins + 50, 1).Rate(px, pz), "nothing depends on what was asked before");
        _rain.Gather(begins + 50, 1, false, false);
        Expect(_rain.Rate(px, pz) == 0 && !_rain.Fallen(px, pz), "no rain where no storms roam");
    }

    private void Frequency()
    {
        (string Name, double X, double Z)[] places = [("Kite Field", 60, 670), ("Long Beach", 2940, 134), ("The Blow", 1414, -188),
            ("Fern ford", -304, -811), ("Painted Slots", 100, 1500), ("Saltworks", -1241, 1840), ("Battery", -2161, -879), ("Heron Flats", -60, -1038)];
        const int rides = 60;
        const double hours = 2;
        double least = 1, most = 0;
        foreach (var (name, x, z) in places)
        {
            int wet = 0, showers = 0, heavy = 0, all = 0;
            for (int ride = 0; ride < rides; ride++)
            {
                bool now = false;
                for (double t = 0; t < hours * 3600; t += 4, all++)
                {
                    double rate = At(t, 7919L * ride % 100000).Rate(x, z);
                    if (rate > .5) wet++;
                    if (rate > .5 && !now) showers++;
                    if (rate > 60) heavy++;
                    now = rate > .5;
                }
            }
            double share = (double)wet / all;
            (least, most) = (Min(least, share), Max(most, share));
            GD.Print($"  {name,-14} rain {share,6:P1} of the time, {showers / hours / rides:F1} showers an hour, downpour {(double)heavy / all:P1}");
        }
        Expect(least > .004 && most < .08, "mostly fair weather, and a shower now and then everywhere");

        var firsts = new List<double>();
        int thunder = 0;
        for (long ride = 0; ride < 300; ride++)
        {
            double first = 0;
            for (int pass = 1; pass <= 15; pass++)
            {
                if (!Shower.Behind(pass, ride * 331).Thunder) continue;
                thunder++;
                if (first == 0) first = StormFront.Make(pass, ride * 331).Start / 60;
            }
            firsts.Add(first);
        }
        GD.Print($"  {thunder / 300.0 / 2:F1} thunderstorms an hour, the first {firsts.Min():F0} to {firsts.Max():F0} min into a ride");
        Expect(thunder == 300 * 5 && firsts.Max() < 15, "a thunderstorm every twenty-four minutes");
    }

    private void Monsoon()
    {
        bool early = true, often = true, same = true;
        foreach (var (x, z) in new[] { (60.0, 670.0), (2940.0, 134.0), (-2161.0, -879.0), (100.0, 2100.0) })
        {
            early &= At(14, 5, true).Rate(x, z) == 0 && At(22, 5, true).Rate(x, z) > 1 && At(60, 5, true).Rate(x, z) > 40;
            for (int pass = 0; pass < 8; pass++) often &= At(480 * pass + 115, 5, true).Rate(x, z) > 90;
            same &= At(115, 5, true).Rate(x, z) == At(115, 5, true).Rate(0, 0);
        }
        Expect(early && often && same, "under Rain it pours everywhere after half a minute, and every eight minutes");
    }

    private void Strikes()
    {
        bool under = true, seldom = true;
        int strikes = 0;
        double last = double.NegativeInfinity;
        for (double t = 0; t < 7200; t += .5)
        {
            var bolt = At(t, 234).Struck;
            if (bolt.Time == last || double.IsInfinity(bolt.Time)) continue;
            under &= At(bolt.Time, 234).Rate(bolt.X, bolt.Z) > 20 && bolt.Time <= t && bolt.Time > t - .6;
            seldom &= bolt.Time - last > 8;
            last = bolt.Time;
            strikes++;
        }
        GD.Print($"  {strikes} strikes in two hours");
        Expect(under && seldom && strikes is > 10 and < 60, "lightning strikes now and then, where it pours");
    }

    private void Survey()
    {
        const string dir = "assets/island/";
        if (!File.Exists(dir + "height.bin")) return;
        var h = File.ReadAllBytes(dir + "height.bin");
        double Bed(int x, int z) => BitConverter.ToUInt16(h, 2 * ((z / 2 + 2048) * 4096 + x / 2 + 2048)) / 128.0 - 64;
        double low = double.PositiveInfinity, high = double.NegativeInfinity;
        for (int t = 0; t < Swell.Period; ++t)
        {
            double y = Sea.Tide(t);
            low = Min(low, y);
            high = Max(high, y);
        }
        double bar = double.PositiveInfinity;
        for (int i = 0; i <= 320; ++i)
            bar = Min(bar, Bed(2050 + 510 * i / 320, -2250 - 390 * i / 320));
        // A flooded line across the whole spit rules out a dry detour.
        double ridge = double.NegativeInfinity;
        for (int z = -3000; z <= -2100; z += 2) ridge = Max(ridge, Bed(2300, z));
        Expect(low < bar && high > ridge, "Lantern Key route fully exposed then cut off");
        if (!File.Exists(dir + "cover.bin")) return;
        var cover = File.ReadAllBytes(dir + "cover.bin");
        int mud = 0;
        for (int z = -2000; z < 0; z += 4)
            for (int x = -1200; x < 400; x += 4)
            {
                int i = (z / 4 + 1024) * 2048 + x / 4 + 1024;
                double bed = Bed(x, z);
                if (Pow(x + 120, 2) + Pow(z + 1500, 2) < 500 * 500 && cover[8 * i + 3] > 127 && low < bed && high > bed) ++mud;
            }
        GD.Print($"  Lantern sill {bar:F2} m, {mud * 16} m² of tidal mud");
        Expect(mud > 500, "tide covers and uncovers Heron mudflats");
    }

    private void Costs()
    {
        var (_, x, z, begins) = Heaviest(1);
        Measure("a tick", i => { _rain.Gather(begins + i * .00001, 1, true, false); return _rain.Now; });
        Measure("dry ground", i => At(begins - 300, 1).Kept(x, z, 300));
        Measure("rain", i => At(begins + 40, 1).Rate(x, z));
        Measure("wet ground", i => At(begins + 40, 1).Kept(x, z, 300));
    }

    private void Measure(string label, Func<int, double> sample)
    {
        const int n = 100000;
        double sum = 0;
        for (int i = 0; i < 10000; ++i) sum += sample(i);
        long bytes = GC.GetAllocatedBytesForCurrentThread();
        long start = Stopwatch.GetTimestamp();
        for (int i = 0; i < n; ++i) sum += sample(i);
        double ns = Stopwatch.GetElapsedTime(start).TotalNanoseconds / n;
        long used = GC.GetAllocatedBytesForCurrentThread() - bytes;
        GD.Print($"  {label}: {ns:F0} ns, {used} bytes allocated");
        Expect(used == 0 && double.IsFinite(sum), $"{label} hot path");
    }
}
