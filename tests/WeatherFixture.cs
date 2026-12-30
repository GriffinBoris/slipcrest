using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Weather;
using System.Diagnostics;
using static System.Math;
using static Slipcrest.Simulation.MathEx;
using File = System.IO.File;
using Sea = Slipcrest.Simulation.Weather.Sea;
using Soil = Slipcrest.Simulation.Weather.Soil;

namespace Slipcrest.Tests;

public partial class WeatherFixture : RefCounted
{
    private int _checks, _failures;

    private void Expect(bool ok, string message)
    {
        ++_checks;
        if (ok) return;
        if (++_failures <= 12) GD.PrintErr("FAIL ", message);
    }

    public int Check()
    {
        Integration();
        Weather();
        Floods();
        Waves();
        Survey();
        Costs();
        GD.Print($"Island weather: {_checks} checks, {_failures} failures");
        return _failures == 0 ? 0 : 1;
    }

    public void Timeline(long seed)
    {
        GD.Print($"Seed {seed}, rain and mud at Kite Field, Fern at the ford, swell off Blackreach");
        GD.Print("  mm:ss   mm/h  cloud  wet mm  pool mm  Fern %  slot %  tide m  swell m  lightning");
        for (int t = 0; t <= 1800; t += 15)
        {
            var air = Rain.At(60, 670, t, seed);
            var mud = Soil.Materials[3].At(60, 670, t, seed);
            var river = Runoff.At(t, seed);
            var sea = Sea.At(t, seed);
            var bolt = Rain.NextLightning(t - 15, seed);
            string flash = bolt.Time <= t ? $"({bolt.X:0},{bolt.Z:0})" : "";
            GD.Print($"  {t / 60:00}:{t % 60:00} {air.Rate,6:F1} {air.Cloud,6:P0} {mud.Water,7:F2} " +
                $"{mud.Puddle * 1000,8:F2} {river.Stage(-430, -585),7:P0} {river.Slots,7:P0} " +
                $"{sea.Tide.Level,7:F2} {sea.State(-2250, 1550).Height,8:F2}  {flash}");
        }
    }

    private void Integration()
    {
        // Independent midpoint quadrature of the complete local rain history.
        const double dt = .05;
        double maxError = 0;
        foreach (long seed in new long[] { 1, 2, 3, -73 })
        {
            var bolt = Rain.NextLightning(35000, seed);
            foreach (double offset in new[] { -20, 0, 45, 88, 197, 380, 612 })
                foreach (var (life, rise) in new[] { (35, 0), (95, 0), (590, 0), (305, 78), (100, 22) })
                {
                    double mm = 0, now = bolt.Time + offset;
                    for (double age = dt / 2; age < life; age += dt)
                    {
                        double weight = age < rise ? age / rise : (life - age) / (life - rise);
                        mm += Rain.At(bolt.X, bolt.Z, now - age, seed).Rate * weight * dt / 3600;
                    }
                    double exact = Rain.Stored(bolt.X, bolt.Z, now, seed, life, rise);
                    maxError = Max(maxError, Abs(mm - exact));
                }
        }
        GD.Print($"  Worst retention and runoff error {maxError:G3} mm");
        Expect(maxError < .000002, "closed form agrees with fine rain integration");
    }

    private void Weather()
    {
        int dry = 0, sunny = 0, count = 0, heavy = 0, light = 0;
        bool bounds = true, gaps = true, continuous = true, forecast = true;
        foreach (long seed in new long[] { 0, 1, -231, long.MaxValue })
            for (int i = 0; i < 36000; ++i)
            {
                double t = i + .125;
                var p = new Vector3(i * 713 % 6000 - 3000, 0, i * 1237 % 6000 - 3000);
                var a = Rain.At(p.X, p.Z, t, seed);
                var b = Rain.At(p.X + .001, p.Z - .001, t + .001, seed);
                var dust = StormFront.At(t, seed);
                var soil = Soil.Materials[i % 8];
                var m = soil.At(p.X, p.Z, t, seed);
                var n = soil.At(p.X + .001, p.Z - .001, t + .001, seed);
                gaps &= a.Rate == 0 || (dust.Veil(p) == 0 && dust.Gust(p) == 0);
                bounds &= a.Rate is >= 0 and <= 160 && a.Cloud is >= 0 and <= 1 && a.Gust is > -3 and < 10 &&
                    m.Water >= 0 && m.Water <= soil.CapacityMm && m.Puddle is >= 0 and < .005;
                continuous &= Abs(a.Rate - b.Rate) < .01 && Abs(a.Cloud - b.Cloud) < .001 &&
                    Abs(a.Gust - b.Gust) < .002 && Abs(m.Water - n.Water) < .0001 &&
                    Abs(m.Puddle - n.Puddle) < .000001;
                if (a.Due > 0 && double.IsFinite(a.Due))
                    forecast &= Rain.At(p.X, p.Z, t + a.Due + 1, seed).Rate > 0 && a.Distance == a.Due * StormFront.Speed;
                if (p.Length() > 2700) continue;
                ++count;
                if (a.Rate == 0) ++dry;
                if (a.Cloud < .1 && dust.Veil(p) == 0) ++sunny;
                if (a.Rate >= 70) ++heavy;
                if (a.Rate is > 0 and < 25) ++light;
            }
        GD.Print($"  Dry {(double)dry / count:P1}, clear {(double)sunny / count:P1}, downpour {(double)heavy / count:P1}");
        Expect(gaps, "dust and rain never share ground");
        Expect(bounds && continuous, "bounded continuous rain, gusts and moisture");
        Expect(forecast, "rain arrives when forecast");
        Expect((double)dry / count is > .75 and < .96 && sunny > count * .55 && light > 3 * heavy && heavy > 0,
            "mostly sunny with brief downpours and frequent light rain");

        double last = 0;
        int gusts = 0, lulls = 0;
        for (int t = 0; t < 3600; t++)
        {
            var air = Rain.At(0, 0, t, 1);
            if (air.Due is > 0 and < 10 && air.Gust > 1) ++gusts;
            if (air.Rate == 0 && air.Gust < -.2) ++lulls;
        }
        Expect(gusts > 20 && lulls > 20, "gust before rain and lull on its trailing edge");
        var peak = Rain.NextLightning(36000, 1);
        // Showers of the next storm may follow at once. Take a downpour with a dry spell behind it.
        while (Enumerable.Range(60, 100).Any(s => Rain.At(peak.X, peak.Z, peak.Time + s, 1).Rate > 0))
            peak = Rain.NextLightning(peak.Time, 1);
        double after = peak.Time + 160;
        double Water(int material) => Soil.Materials[material].At(peak.X, peak.Z, after, 1).Water;
        Expect(Water(0) == 0 && Water(4) == 0 && Water(1) > 0 && Water(3) > 0, "sand and rock dry before mud and turf");
        for (int i = 0; i < 100; ++i)
        {
            var bolt = Rain.NextLightning(last, 234);
            Expect(bolt.Time > last && Rain.At(bolt.X, bolt.Z, bolt.Time, 234).Rate > 65,
                "lightning advances within a downpour");
            last = bolt.Time;
        }
        var first = Rain.NextLightning(36000, 78);
        var before = Sample(first.Time);
        for (int i = 100; i >= 0; --i) Sample(i * 19);
        Expect(before == Sample(first.Time) && Rain.NextLightning(36000, 78) == first,
            "unchanged by out-of-order samples after ten hours");

        static (Air, Wetness, Runoff, Surface) Sample(double t) =>
            (Rain.At(0, 0, t, 78), Soil.Materials[3].At(0, 0, t, 78), Runoff.At(t, 78),
                Sea.At(t, 78).Sample(456, 123, .4, .75, new(1, 0, .8)));
    }

    private void Floods()
    {
        int floods = 0, flashes = 0, puddles = 0;
        bool safe = true, bounded = true, falls = true;
        var last = Runoff.At(-1, 87);
        for (int t = 0; t <= 36000; ++t)
        {
            var r = Runoff.At(t, 87);
            var channel = r.Channel(-430, -585, 0, 1, 2, -1);
            var slot = r.Canyon(0, 1, 0, 1);
            var hint = Runoff.Warning(t - 40, 87);
            bounded &= r.Fern is >= 0 and <= 1 && r.Feeder is >= 0 and <= 1 && r.Slots is >= 0 and <= 1 &&
                Abs(r.Fern - last.Fern) < .05 && Abs(r.Slots - last.Slots) < .09 &&
                slot.Depth <= .72 && slot.Z <= 4.8 && channel.Depth < 1.6 && channel.X <= 3.1;
            var prev = last.Channel(-430, -585, 0, 1, 2, -1);
            if (channel.Depth >= .85 && prev.Depth < .85)
            {
                ++floods;
                safe &= hint == r && Runoff.At(t - 40, 87).Channel(-430, -585, 0, 1, 2, -1).Depth < .55;
                falls &= Runoff.At(t + 360, 87).Stage(-430, -585) < .25;
            }
            if (slot.Depth >= .35 && last.Canyon(0, 1, 0, 1).Depth < .35)
            {
                ++flashes;
                safe &= hint == r && Runoff.At(t - 40, 87).Slots < .1;
                falls &= Runoff.At(t + 150, 87).Slots < .1;
            }
            if (Soil.Materials[3].At(60, 670, t, 87).Puddle > .0002) ++puddles;
            last = r;
        }
        Expect(floods > 5 && flashes > 5 && safe, "40 s flood warning while both crossings are shallow");
        Expect(bounded && falls, "floods retreat in minutes");
        Expect(puddles > 100, "standing water after heavy rain");
        Expect(last.Channel(0, 0, 1, 2, 0, 0) == new StreamWater(2, 1, 0, 0), "still lakes ignore runoff");
    }

    private void Waves()
    {
        bool bounded = true, smooth = true, rip = false, runup = false, ebb = false;
        double error = 0, min = 10, max = 0;
        int first = -1, later = -1;
        for (int t = 0; t < 36000; ++t)
        {
            const double dt = .0001;
            double bed = (t % 140) * .07 - 6;
            var sea = Sea.At(t, 107);
            var state = sea.State(-2250, 1550);
            if (first < 0 && state.Height > 2) first = t;
            if (later < 0 && sea.State(2360, 380).Height > 2) later = t;
            min = Min(min, state.Height);
            max = Max(max, state.Height);
            double depth = sea.Tide.Level - bed;
            var a = sea.Sample(-2250, 1550, depth, 1, new(1, 0, 1.5));
            var nextSea = Sea.At(t + dt, 107);
            var nextWater = nextSea.Sample(-2250, 1550, nextSea.Tide.Level - bed, 1, new(1, 0, 1.5));
            smooth &= Abs(a.X - nextWater.X) < .002 && Abs(a.Z - nextWater.Z) < .002;
            var b = sea.Sample(-2250 + dt, 1550 + dt, depth, 1, new(1, 0, 1.5));
            var plain = sea.Sample(-2250, 1550, depth, 1, new(1, 0, 0));
            double Level(double time)
            {
                var next = Sea.At(time, 107);
                return next.Sample(-2250, 1550, next.Tide.Level - bed, 1, new(1, 0, 1.5)).Level;
            }
            double slope = (Level(t + dt) - Level(t - dt)) / (2 * dt);
            error = Max(error, Abs(a.Rise - slope));
            bounded &= Abs(a.Level - sea.Tide.Level) < 2.5 && Abs(a.X) < 7 && Abs(a.Z) < 4 &&
                Abs(a.Rise) < 4 && state.Period is > 4 and < 8 && Abs(state.X * state.X + state.Z * state.Z - 1) < 1e-10;
            smooth &= Abs(a.Level - b.Level) < .001 && Abs(a.X - b.X) < .001 && Abs(a.Z - b.Z) < .001;
            rip |= plain.X - a.X > 1;
            runup |= depth < -.1 && a.Level > bed && a.X > 0;
            ebb |= depth < 0 && a.Level > bed && a.X < 0;
            double due = Tide.Due(bed, t, 107);
            if (Abs(bed) < Tide.Range)
                bounded &= due > 0 && due < Tide.Period && Abs(Tide.At(t + due, 107).Level - bed) < 1e-10;
            else bounded &= double.IsPositiveInfinity(due);
        }
        Expect(first >= 0 && later > first + 90 && min < .5 && max > 2.5, "swell reaches Blackreach first");
        Expect(bounded && smooth, "continuous bounded waves and tide predictions");
        Expect(error < .00001, $"vertical speed matches centred differences, worst error {error}");
        Expect(rip && runup && ebb, "offshore rip, shore wash and return flow");
    }

    private void Survey()
    {
        const string dir = "assets/island/";
        if (!File.Exists(dir + "height.bin")) return;
        var h = File.ReadAllBytes(dir + "height.bin");
        double Bed(int x, int z) => BitConverter.ToUInt16(h, 2 * ((z / 2 + 2048) * 4096 + x / 2 + 2048)) / 128.0 - 64;
        double low = double.PositiveInfinity, high = double.NegativeInfinity;
        for (int t = 0; t < Tide.Period; ++t)
        {
            double y = Tide.At(t, 321).Level;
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
        if (!File.Exists(dir + "cover.bin") || !File.Exists(dir + "water.bin")) return;
        var cover = File.ReadAllBytes(dir + "cover.bin");
        var water = File.ReadAllBytes(dir + "water.bin");
        int mud = 0, ford = 0;
        for (int z = -2000; z < 0; z += 4)
            for (int x = -1200; x < 400; x += 4)
            {
                int i = (z / 4 + 1024) * 2048 + x / 4 + 1024;
                double bed = Bed(x, z);
                if (Pow(x + 120, 2) + Pow(z + 1500, 2) < 500 * 500 && cover[8 * i + 3] > 127 &&
                    low < bed && high > bed) ++mud;
                int raw = BitConverter.ToUInt16(water, 4 * i);
                if (raw == 0) continue;
                double vx = (sbyte)water[4 * i + 2] / 16.0, vz = (sbyte)water[4 * i + 3] / 16.0;
                var dry = default(Runoff).Channel(x, z, bed, raw / 128.0 - 64, vx, vz);
                var flood = new Runoff(1, 1, 0).Channel(x, z, bed, raw / 128.0 - 64, vx, vz);
                if (dry.Depth is > 0 and < .4 && flood.Depth > 1 && flood.X * flood.X + flood.Z * flood.Z > 4) ++ford;
            }
        GD.Print($"  Lantern sill {bar:F2} m, {mud * 16} m² of tidal mud, {ford} flowing ford samples");
        Expect(mud > 500, "tide covers and uncovers Heron mudflats");
        Expect(ford > 100, "surveyed channel changes from splash to sideways current");
    }

    private void Costs()
    {
        var sea = Sea.At(36000, 42);
        var rain = Soil.Materials[3];
        Measure("rain", i => Rain.At(0, 0, i * .02, 42).Rate);
        Measure("soil", i => rain.At(0, 0, i * .02, 42).Water);
        Measure("catchments", i => Runoff.At(i * .02, 42).Fern);
        Measure("sea frame", i => Sea.At(i * .02, 42).Tide.Level);
        Measure("surface", i => sea.Sample(2000 + i * .001, 0, .6, .8, new(-1, 0, 1)).Level);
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
        GD.Print($"  {label}: {ns:F0} ns/call, {used} bytes allocated");
        Expect(used == 0 && double.IsFinite(sum), $"{label} hot path");
    }
}
