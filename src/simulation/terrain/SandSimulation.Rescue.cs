using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

public partial class SandSimulation
{
    // Cut the two rear wheel pockets to the deeper overlapping surface.
    // Place their actual displaced volume behind the axle in a single batch.
    internal void RescuePit(Vector2 origin, Vector2 line, double track, double depth)
    {
        var side = new Vector2(line.Y, -line.X);
        var first = (Vector2I)(origin / (float)Pitch).Round();
        int extent = (int)Ceiling((2.55 + track) / Pitch);
        var bank = new List<(Vector2I Key, double Weight)>();
        double amount = 0, fill = 0;
        for (int z = -extent; z <= extent; ++z)
            for (int x = -extent; x <= extent; ++x)
            {
                var key = first + new Vector2I(x, z);
                var offset = (Vector2)key * (float)Pitch - origin;
                float a = offset.Dot(line);
                double b = Abs(offset.Dot(side)) - track;
                double target = -depth + Max(0, new Vector2(a, (float)b).Length() - .15) * .59;
                if (target < 0)
                {
                    double height = _grid.Height(key);
                    double cut = Supply(key, height, Max(0, height - target));
                    Transfer(key, -cut);
                    amount += cut;
                }
                double weight = 1 - Smooth(.13, .93, new Vector2((float)(a + 1.53), (float)b).Length());
                if (weight <= 0) continue;
                bank.Add((key, weight));
                fill += weight;
            }
        foreach (var (key, weight) in bank) Transfer(key, amount * weight / fill);
        _grid.Flush();
    }
}
