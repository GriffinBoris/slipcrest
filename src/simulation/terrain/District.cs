#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class District : RefCounted
{
    // Fast travel stops approach from -Z. The service lane and foundry road
    // are open down the middle. Heights match district_floor in the GPU field.
    public static readonly Vector2 GARAGE = new Vector2(-214, -238);
    public static readonly Vector2 MINE = new Vector2(338, 370);
    public static readonly Vector2 PARK = new Vector2(-484, 390);
    public static readonly GArray SITES = new GArray { GARAGE - new Vector2(0, 38), MINE - new Vector2(0, 42), PARK };
    public static readonly GArray NAMES = new GArray { "Copper Wells", "Iron Cut", "Six Pack" };
    public static readonly GArray SHOPS = new GArray { new Vector2(-15, -18), new Vector2(-15, 0), new Vector2(-15, 18), new Vector2(16, -18), new Vector2(16, 18) };
    public static readonly GArray CRUSHERS = new GArray { new Vector2(-17, -11), new Vector2(-17, 11), new Vector2(17, 11) };

    public static double ground(double x, double z)
    {
        return TerrainField.Ground(x, z);
    }
}
