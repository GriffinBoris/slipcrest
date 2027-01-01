using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;

namespace Slipcrest.Runtime;

/// <summary>The sand around the ship in the dunes for tests.</summary>
public partial class DriftFixture : RefCounted
{
    public Vector3 Lie(double seconds, long seed) => Drifts.Lie(seconds, seed, true);

    /// <summary>When the sand next begins to move and when it lies still again.</summary>
    public Vector2 Next(double seconds, long seed)
    {
        double from = -1;
        for (double t = seconds; t < seconds + 36000; t += 2)
        {
            bool moves = Lie(t, seed).DistanceTo(Lie(t + 2, seed)) > 1e-4;
            if (moves && from < 0) from = t;
            if (!moves && from >= 0) return new((float)from, (float)t);
        }
        return new(-1, -1);
    }
}
