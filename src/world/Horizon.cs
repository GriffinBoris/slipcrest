using Godot;
using Slipcrest.Gameplay;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Runtime;

namespace Slipcrest.World;

/// <summary>The sites and trailside groups of the whole view, far beyond the
/// ones a rider can touch. Placement comes from DesertMap and Trailside, so a
/// distant grove or arch stands exactly where the rider will find it.</summary>
internal sealed class Horizon
{
    internal const int Cell = (int)DesertMap.CELL;
    internal readonly record struct Stop(Vector2 Center, List<(string Kind, Transform3D Pose)> Props);
    private readonly DesertMap _map = new();
    private readonly Dictionary<Vector2I, List<Stop>> _cells = [];

    internal void Clear() => _cells.Clear();

    internal List<Stop> At(Sand world, Vector2I cell)
    {
        if (_cells.TryGetValue(cell, out var stops)) return stops;
        if (_map.world_seed != world.world_seed) _map.reset(world);
        _cells.Add(cell, stops = []);
        var area = new Rect2((Vector2)(cell * Cell), Vector2.One * Cell);
        Add(world, stops, cell);
        for (int n = 0; n < Places.All.Length; n++)
            if (area.HasPoint(Places.All[n].At)) Add(world, stops, new(n, -1000000));
        Trailside.Survey(world, area, stops);
        return stops;
    }

    private void Add(Sand world, List<Stop> stops, Vector2I key)
    {
        if (_map.locate(key, world) is not { } site) return;
        _map.populate(site, world);
        stops.Add(new(site.center, site.Landmarks));
    }

    /// <summary>The far forms of the palms and thorn trees, or of the bushes.</summary>
    internal void Grow(Sand world, Vector2I cell, bool trees, PlantList into)
    {
        foreach (var stop in At(world, cell))
            foreach (var (kind, pose) in stop.Props)
            {
                if (kind is not ("palm" or "tree" or "bush") || trees != (kind != "bush")) continue;
                float key = Mathf.PosMod(pose.Origin.X * .37f + pose.Origin.Z * .73f, 1);
                into.Add(pose, Colors.White, DesertPlants.Form(kind), 0, DesertPlants.Near(kind), trees ? 1700 + 400 * key : 330 + 270 * key);
            }
    }
}
