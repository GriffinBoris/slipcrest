using Godot;
using static System.Math;

namespace Slipcrest.Simulation.Terrain;

public partial class SandSimulation
{
    // Suspended clumps fan out while sinking. The discrete tent sums to
    // radius² per axis at any subcell position, including across a tile
    // boundary. Its integral is exactly the material carried by this packet.
    private void SettleSediment(Vector2 at, double amount, Vector2 spread, double age)
    {
        double diffusion = Sqrt(.012 * age) / Pitch;
        int radius = Clamp((int)Ceiling(Max(2 + diffusion + .35 * spread.Length(), Sqrt(amount / .025))), 2, 12);
        var center = (Vector2I)at.Floor();
        var fraction = at - (Vector2)center;
        double scale = amount / (radius * radius * radius * radius);
        for (int z = 1 - radius; z <= radius; ++z)
        {
            double row = scale * (radius - Abs(z - (double)fraction.Y));
            for (int x = 1 - radius; x <= radius; ++x)
            {
                double share = row * (radius - Abs(x - (double)fraction.X));
                Transfer(center + new Vector2I(x, z), share, bank: true);
            }
        }
        _grid.Flush();
    }
}
