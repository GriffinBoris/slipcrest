using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

// Offsets from the service yard and mine are shared by scenery and collisions.
internal static class District
{
    internal static readonly Vector2 GARAGE = TerrainField.Garage, MINE = TerrainField.Mine, PARK = TerrainField.Jumps;
    internal static readonly Vector2[] SHOPS = [new(-15, -18), new(-15, 0), new(-15, 18), new(16, -18), new(16, 18)];
    internal static readonly Vector2[] CRUSHERS = [new(-17, -11), new(-17, 11), new(17, 11)];
}
