using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

/// <summary>Something solid in a yard: its centre, how far it holds the middle
/// of a machine away on each axis, and its height.</summary>
internal readonly record struct Solid(Vector2 At, Vector2 Reach, float Height = 5);

// Offsets from the service yard and mine are shared by scenery and collisions.
internal static class District
{
    internal static readonly Vector2 GARAGE = TerrainField.Garage, MINE = TerrainField.Mine, PARK = TerrainField.Jumps;
    internal static readonly Vector2[] SHOPS = [new(-15, -18), new(-15, 0), new(-15, 18), new(16, -18), new(16, 18)];
    internal static readonly Vector2[] CRUSHERS = [new(-17, -11), new(-17, 11), new(17, 11)];
    internal static readonly Vector2 PRICES = new(7.6f, -9.4f);
    internal const float Wires = -24, Span = 27;
    // The canopy's columns stand on the pump islands.
    internal static readonly Solid[] Town =
    [
        .. SHOPS.Select(at => new Solid(at, new(6.6f, 5.6f))),
        .. new Vector2[] { new(-5, -3.85f), new(-5, 3.85f), new(5, -3.85f), new(5, 3.85f) }.Select(at => new Solid(at, new(1.2f, 2.4f), 2.4f)),
        new(PRICES, new(1.6f, .9f)),
        .. new[] { -Span, 0, Span }.Select(z => new Solid(new(Wires, z), new(.75f, .75f)))
    ];
    internal static readonly Solid[] Yard = [.. CRUSHERS.Select(at => new Solid(at, new(4.1f, 4.1f)))];
}
