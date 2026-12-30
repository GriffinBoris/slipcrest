using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;

namespace Slipcrest.Gameplay;

/// <summary>Choose a seeded ridge with a smooth approach and a safe landing corridor downwind.</summary>
public partial class DropScout : RefCounted
{
    public static Vector2 Scout(SandSimulation sand, long seed, Vector2 fallback)
    {
        using var random = new RandomNumberGenerator { Seed = (ulong)(seed ^ 0x43F35) };
        var start = fallback;
        double best = double.NegativeInfinity;
        for (int i = 0; i < 672; i++)
        {
            double x = random.RandfRange(-7720, 7720), z = random.RandfRange(-7720, 7720);
            // Stay out of Launch Valley, the canyon and its mesa tops.
            if (Abs(x) < 2100 && z is > -1600 and < 2620) continue;
            double h = sand.Base(x, z);
            if (h < 48) continue;
            double grade = (sand.Base(x, z - 4) - sand.Base(x, z + 4)) * .125;
            double camber = Abs(sand.Base(x - 4, z) - sand.Base(x + 4, z)) * .125;
            if (grade is < -.06 or > .41 || camber > .29) continue;
            double drop = h - sand.Base(x, z + 180), roll = h - sand.Base(x, z + 42);
            if (roll < 1 || drop < 13) continue;
            double score = h * .24 + Min(drop, 38) - Abs(roll - 4) * 1.32 - camber * 99 - Abs(grade - .09) * 42;
            if (score <= best) continue;
            double previous = h, priorGrade = grade;
            for (int along = 12; along <= 120; along += 12)
            {
                double forward = sand.Base(x, z + along);
                double side = Abs(sand.Base(x - 11, z + along) - sand.Base(x + 11, z + along));
                double slope = (previous - forward) / 12;
                score -= Max(0, side - 4) * .34 + Max(0, Abs(slope) - .49) * 9;
                score -= Max(0, Abs(priorGrade - slope) - .25) * 8;
                priorGrade = slope;
                previous = forward;
            }
            if (score <= best) continue;
            start = new((float)x, (float)z);
            best = score;
        }
        return start;
    }
}
