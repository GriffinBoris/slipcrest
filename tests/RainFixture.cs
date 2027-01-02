using Godot;
using Slipcrest.Gameplay;
using Slipcrest.Runtime;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Weather;
using System.Security.Cryptography;
using Slipcrest.World;
using static System.Math;

namespace Slipcrest.Tests;

/// <summary>What rain makes of the ground, all over the surveyed island and under "Rain", where a
/// thunderstorm begins fifteen seconds into the ride and lasts for three and a half minutes.</summary>
public partial class RainFixture : RefCounted
{
    private const double Soaked = 190, Over = 250;
    private int _checks, _failures;

    private void Expect(bool ok, string message)
    {
        ++_checks;
        if (ok) return;
        if (++_failures <= 12) GD.PrintErr("FAIL ", message);
    }

    public Vector2I Check()
    {
        Soils();
        Tracks();
        Dry();
        Smooth();
        Covered();
        var print = SHA256.HashData(Godot.FileAccess.GetFileAsBytes("res://assets/island/height.bin"));
        Expect(Floods.Survey.AsSpan(0, Floods.Fingerprint).SequenceEqual(print), "floods.bin belongs to this height.bin, or run python3 tools/floods.py");
        return new(_checks, _failures);
    }

    /// <summary>Where a track is level for forty metres and turns to the deepest mud, and the way along it.</summary>
    public static Vector3 Muddiest()
    {
        using var wet = At(Soaked);
        double best = 0;
        Vector3 found = default;
        foreach (var track in Trail.All)
            for (float s = 20; s < track.Length - 40; s += 10)
            {
                double least = 1;
                var (from, to) = (track.At(s), track.At(s + 30));
                for (float t = -5; t <= 40 && least > best; t += 5)
                {
                    var p = track.At(s + t);
                    least = Min(least, Island.Soggy(p.X, p.Y) ? 0 : Wet(wet, p.X, p.Y).Mud - 5 * Max(0, Island.Slope(p.X, p.Y) - .04) - .2 * p.DistanceTo(from + (to - from) * t / 30));
                }
                if (least > best) (best, found) = (least, new(from.X, from.Y, Atan2f(to.X - from.X, to.Y - from.Y)));
            }
        return found;
    }

    private static float Atan2f(float x, float y) => (float)Atan2(x, y);

    private static Sand At(double seconds, bool rains = true)
    {
        var sand = new Sand { monsoon = rains, sky_offset = seconds };
        sand.sample_air();
        return sand;
    }

    private static Wash Wet(Sand sand, double x, double z) => sand.soil.Water(x, z, sand.soil.Height(x, z));

    // The same points everywhere on dry land, and nowhere in a lake, a stream or the surf.
    private static IEnumerable<(double X, double Z)> Land(int count)
    {
        for (int i = 0, found = 0; found < count; i++)
        {
            double x = (.5 + i * .7548776662) % 1 * 6000 - 3000, z = (.5 + i * .5698402910) % 1 * 6000 - 3000;
            if (Island.Height(x, z) < 1 || Island.Soggy(x, z)) continue;
            found++;
            yield return (x, z);
        }
    }

    // Rock and turf lose a seventh of their grip at most, and sand nothing.
    private void Soils()
    {
        using Sand dry = At(0, false), wet = At(Soaked);
        var least = new double[8];
        var (moist, firm, mud, pool) = (new double[8], new double[8], new double[8], new double[8]);
        var count = new int[8];
        Array.Fill(least, 1);
        double worst = 1;
        foreach (var (x, z) in Land(40000))
        {
            var wash = Wet(wet, x, z);
            double left = wet.soil.Grip(x, z, wash) / dry.soil.Grip(x, z, default);
            worst = Min(worst, left);
            int soil = (int)Island.Dominant(x, z);
            if (Island.Share(x, z, (Soil)soil) < .9 || Island.Wear(x, z) > .05) continue;
            count[soil]++;
            least[soil] = Min(least[soil], left);
            moist[soil] += wash.Moisture;
            firm[soil] += wash.Beach;
            mud[soil] = Max(mud[soil], wash.Mud);
            if (wash.Depth > 0) pool[soil]++;
        }
        for (int i = 0; i < 8; i++)
        {
            if (count[i] == 0) continue;
            GD.Print($"  {(Soil)i,-10} keeps {least[i]:P0} of its grip, {moist[i] / count[i]:P0} wet, firm as a beach {firm[i] / count[i]:P0}, puddles on {pool[i] / count[i]:P0}, mud up to {mud[i]:F2}");
            Expect(moist[i] / count[i] > .5, $"a thunderstorm soaks {(Soil)i}");
        }
        Expect(worst > .85, $"rain takes at most a seventh of the grip, {1 - worst:P1}");
        foreach (var soil in new[] { Soil.Lava, Soil.Sandstone, Soil.Turf, Soil.Salt }) Expect(least[(int)soil] < .9, $"wet {soil} is a little slippery");
        Expect(least[0] > .98 && firm[0] / count[0] > .3 && mud.Max() < .1, "damp sand carries better, and nothing but worn earth and clay turns to mud");
    }

    // Where wheels have worn off the turf and the litter, the track is mud for a few minutes, and
    // water stands in its ruts.
    private void Tracks()
    {
        using Sand wet = At(Soaked), late = At(Over + 60);
        int worn = 0, greasy = 0, muddy = 0, still = 0, pools = 0, brim = 0, steep = 0;
        double deepest = 0;
        foreach (var track in Trail.All)
            for (float s = 0; s < track.Length; s += 4)
            {
                var p = track.At(s);
                if (Island.Soggy(p.X, p.Y) || Island.Wear(p.X, p.Y) < .6) continue;
                var wash = Wet(wet, p.X, p.Y);
                worn++;
                deepest = Max(deepest, wash.Bottom);
                if (wash.Mud > .25) greasy++;
                if (wash.Mud > .5)
                {
                    muddy++;
                    if (Wet(late, p.X, p.Y).Mud > .5) still++;
                }
                // A rut of fifteen centimetres in the same place.
                double rut = Water.At(p.X, p.Y, wet.soil.Height(p.X, p.Y) - .15, .15, wet.soil.SeaClock, wet.soil.Weather).Depth;
                if (Island.Slope(p.X, p.Y) < .08 && wash.Mud > .5) { pools++; if (rut > .05) brim++; }
                Expect(rut <= .151 || rut <= wash.Depth + .151, $"water in a rut stays in it, {rut:F2} m");
                if (Island.Slope(p.X, p.Y) > .25 && wash.Depth > 0) steep++;
            }
        GD.Print($"  {(double)greasy / worn:P0} of the worn tracks turn greasy and {(double)muddy / worn:P0} to mud up to {deepest:F2} m deep, {(double)still / muddy:P0} of that a minute and a half later, water stands in {(double)brim / pools:P0} of its level ruts");
        Expect((double)greasy / worn is > .2 and < .5 && (double)muddy / worn is > .08 and < .25 && deepest is > .09 and < .25, "worn earth turns to mud, sand and rock do not");
        Expect(still > .6 * muddy, "mud stays for minutes");
        Expect(brim > .95 * pools && steep == 0, "ruts fill up on level ground, and nothing stands on a slope");
    }

    // Two hours in the usual weather. Ground is wet for seven minutes after its last drop at the
    // most, and the same as ever at any other time. So are the sea, the lakes and the streams.
    private void Dry()
    {
        using Sand fair = At(0, false), before = At(14), within = At(Soaked);
        var spots = Land(1200).ToList();
        for (double x = -3000; x < 3000; x += 97)
            for (double z = -3000; z < 3000; z += 101)
                if (Island.Soggy(x, z)) spots.Add((x, z));
        var rained = new double[spots.Count];
        Array.Fill(rained, double.NegativeInfinity);
        bool same = true, soaked = true;
        int wet = 0, all = 0;
        double longest = 0;
        for (double t = 0; t < 7200; t += 8)
        {
            using var sand = new Sand(3) { fronts = true, sky_offset = t };
            sand.sample_air();
            for (int i = 0; i < spots.Count; i++)
            {
                var (x, z) = spots[i];
                if (sand.soil.Rainfall(x, z) > 0) rained[i] = t;
                double bed = Island.Height(x, z);
                // The height of water that is not there does not matter.
                Wash Under(Sand sky) => Water.At(x, z, bed, 0, t, sky.soil.Weather) is { Depth: > 0 } deep ? deep : Water.At(x, z, bed, 0, t, sky.soil.Weather) with { Surface = 0 };
                bool other = Under(sand) != Under(fair);
                all++;
                if (!other) continue;
                wet++;
                longest = Max(longest, t - rained[i]);
            }
        }
        foreach (var (x, z) in Land(1200))
        {
            same &= fair.soil.Layers(x, z, -.03) == before.soil.Layers(x, z, -.03) && fair.soil.Rained(x, z) == 0 && before.soil.Rained(x, z) == 0;
            soaked &= within.soil.Rained(x, z) > .9;
        }
        GD.Print($"  The island is wet {(double)wet / all:P0} of the time, and dry {longest:F0} s after the last drop at the latest");
        Expect(same && longest is > 200 and < 430, "the ground is as dry as ever where no rain has fallen, and some minutes after it");
        Expect(soaked, "under Rain one thunderstorm wets all of the island");
    }

    // Neither from tick to tick nor from one centimetre to the next may a wheel feel an edge.
    private void Smooth()
    {
        double level = 0, damp = 0, mud = 0, firm = 0, slick = 0;
        void Compare(in Wash a, in Wash b)
        {
            level = Max(level, Abs(a.Depth - b.Depth));
            damp = Max(damp, Abs(a.Moisture - b.Moisture));
            mud = Max(mud, Abs(a.Mud - b.Mud));
            firm = Max(firm, Abs(a.Beach - b.Beach));
            slick = Max(slick, Abs(a.Slick - b.Slick));
        }
        var spots = Land(400).Concat(Trail.All.Where(t => t.Length > 60).SelectMany(t => new[] { t.At(t.Length / 3), t.At(t.Length / 2) }).Select(p => ((double)p.X, (double)p.Y))).ToArray();
        for (int t = 0; t < 500; t += 7)
        {
            using Sand now = At(t), next = At(t + 1 / 120.0);
            foreach (var (x, z) in spots)
            {
                if (Island.Soggy(x, z)) continue;
                double bed = now.soil.Height(x, z) - .1;
                var wash = Water.At(x, z, bed, .1, now.soil.SeaClock, now.soil.Weather);
                Compare(wash, Water.At(x, z, bed, .1, next.soil.SeaClock, next.soil.Weather));
                Compare(wash, Water.At(x + .007, z - .007, bed, .1, now.soil.SeaClock, now.soil.Weather));
            }
        }
        GD.Print($"  Largest step in a tick or a centimetre: water {1000 * level:F2} mm, moisture {damp:F4}, mud {mud:F4}, firmness {firm:F4}, grip {slick:F4}");
        Expect(level < .003 && damp < .012 && mud < .03 && firm < .02 && slick < .005, "no edge that a wheel could feel");
    }

    // The sky does not reach into a mine or under a rock.
    private void Covered()
    {
        using var wet = At(115);
        int floors = 0, decks = 0;
        bool dry = true, open = true;
        for (double x = -3000; x < 3000; x += 3)
            for (double z = -3000; z < 3000; z += 3)
            {
                double roof = wet.soil.Base(x, z);
                // Where the hill is cut away the sky looks in.
                if (Groundwork.Open(x, z, 1)) continue;
                if (wet.soil.Under(x, z, roof - 4) && wet.soil.Height(x, z, roof - 4) is var floor && floor < roof - 3)
                {
                    floors++;
                    dry &= wet.soil.Rainfall(x, z, floor + .6) == 0 && wet.soil.Water(x, z, floor) == default;
                }
                else if (wet.soil.Under(x, z, roof + 9))
                {
                    decks++;
                    open &= wet.soil.Rainfall(x, z, roof + 9) > 60;
                }
            }
        GD.Print($"  {floors} places lie under rock, {decks} on decks");
        Expect(floors > 20 && dry, "no rain under rock");
        Expect(decks > 5 && open, "but on a bridge in the open");
        Expect(wet.soil.Rainfall(0, 0) > 60 && At(0, false).soil.Rainfall(0, 0) == 0, "and a downpour outside");
    }
}
