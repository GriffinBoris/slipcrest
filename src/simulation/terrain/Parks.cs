#nullable disable
using Godot;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

public partial class Parks : RefCounted
{
    public const int WASH = 6;
    public const int WashDrop = RideGame.PARK_START + WASH;
    // A contiguous district beyond the original sandbox. Each launch points +Z.
    public static readonly GArray SITES = new GArray
    {
        new Vector2(11888, 215),
        new Vector2(11908, -686),
        new Vector2(12308, -420),
        new Vector2(12698, -670),
        new Vector2(12498, 464),
        new Vector2(11469, -640),
        new Vector2(Simulation.Terrain.Wash.X, Simulation.Terrain.Wash.Z - 78)
    };
    public static readonly GArray PLACES = new GArray { "Wall Run", "Titan Bowl", "Kite Ridge", "Red Narrows", "Beacon Camp", "Salt Flats", "Heron Wash" };
    public const double X = 12288.0;
    public const int SIZE = 2048;
}
