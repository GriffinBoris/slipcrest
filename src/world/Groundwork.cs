using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.World;

/// <summary>What the ride itself has to know of the landmarks and of everything that
/// lies strewn about: tunnels and solids, but no meshes. It follows from the survey
/// alone, so it is laid out once and every replica has the same.</summary>
internal static class Groundwork
{
    private static readonly TerrainField Field = new();
    private static readonly Lazy<(Landmarks.Site Site, LandmarkModel Model)[]> Models = new(() =>
        Landmarks.Sites.AsParallel().AsOrdered().Select(site => (site, new LandmarkModel(site.Model))).ToArray());
    // Wheels need the tunnels long before anything runs into a stone.
    private static readonly Lazy<(string Name, Passage Passage)[]> Tunnels = new(() =>
        [.. Models.Value.Where(entry => entry.Model.Bores.Length > 0).AsParallel().AsOrdered()
            .Select(entry => (entry.Site.Model, Landmarks.Dig(entry.Model, Landmarks.Pose(entry.Site.At, entry.Site.Yaw, Ground), Surface)))]);
    private static readonly Lazy<Passage[]> Passages = new(() => Array.ConvertAll(Tunnels.Value, tunnel => tunnel.Passage));
    private static readonly Lazy<LandmarkSolids> Built = new(() =>
    {
        var solids = new LandmarkSolids();
        foreach (var (site, model) in Models.Value)
            foreach (var (solid, pose) in Landmarks.Poses(model, Landmarks.Pose(site.At, site.Yaw, Ground), Ground, Tunnel(site.Model))) solids.Add(solid, pose);
        solids.Settle();
        return solids;
    });
    private static readonly Lazy<(LandmarkModel Model, Fragment[][] Fragments, List<Strewn.Piece> Pieces)> Loose = new(() =>
    {
        var model = new LandmarkModel("nature");
        const float half = Island.Half - 40;
        var shapes = Strewn.Shapes(model);
        var pieces = Strewn.Find(shapes, new(-half, -half, 2 * half, 2 * half), Ground, Strewn.Survey, Taken);
        foreach (var (site, center, stones) in Runtime.DesertMap.Breaks()) pieces.AddRange(Strewn.Pile(shapes, site, center, stones, Strewn.Survey));
        return (model, Strewn.Part(model), pieces);
    });
    private static readonly Lazy<CoastalForest> Woods = new(() => new(Field.Lift));
    private static readonly Lazy<LandmarkSolids> All = new(() =>
    {
        var solids = new LandmarkSolids();
        foreach (var block in Built.Value.Blocks) solids.Add(block);
        Strewn.Block(Loose.Value.Model, Loose.Value.Fragments, Loose.Value.Pieces, solids);
        for (int i = 0; i < Forest.Trees.Length; i++)
            if (Forest.Trees[i] is var tree) Timber.Plant(solids, tree.Key, i, tree.Trunk, tree.Pine ? Timber.Pine : Timber.Alder);
        for (int i = 0; i < Plants.Count; i++) Timber.Plant(solids, Plants[i].Key, i, Plants[i].Kind, Plants[i].Pose);
        solids.Settle();
        return solids;
    });
    private static readonly Lazy<List<(uint Key, string Kind, Transform3D Pose)>> Planted = new(() => [.. Runtime.DesertMap.Plants()]);

    /// <summary>The ground that landmarks stand on, without its finest relief.</summary>
    internal static double Ground(double x, double z) => Field.Base(x, z);
    // A mouth is level with the sand outside.
    internal static double Surface(double x, double z) => Field.Base(x, z) + Field.Lift(x, z);

    internal static LandmarkSolids Solids => All.Value;
    internal static CoastalForest Forest => Woods.Value;
    /// <summary>What grows at the sites and can be ridden down.</summary>
    internal static List<(uint Key, string Kind, Transform3D Pose)> Plants => Planted.Value;
    internal static (LandmarkModel Model, Fragment[][] Fragments, List<Strewn.Piece> Pieces) Pieces => Loose.Value;
    internal static IEnumerable<(Landmarks.Site Site, LandmarkModel Model, Passage? Passage)> Sites =>
        Models.Value.Select(entry => (entry.Site, entry.Model, Tunnel(entry.Site.Model)));

    private static Passage? Tunnel(string name) => Array.Find(Tunnels.Value, tunnel => tunnel.Name == name).Passage;

    /// <summary>The tunnels that may pass here.</summary>
    internal static Passage? Passage(double x, double z)
    {
        var at = new Vector2((float)x, (float)z);
        foreach (var passage in Passages.Value)
            if (passage.Bounds.HasPoint(at)) return passage;
        return null;
    }

    internal static IReadOnlyList<Passage> Dug => Passages.Value;

    /// <summary>Whether the ground is cut open within a reach of this place.</summary>
    internal static bool Open(double x, double z, double reach) =>
        Passage(x, z) is { } passage && Array.Exists(passage.Holes, hole => hole.Edge(x, z) < reach);

    /// <summary>Whether nothing can grow here.</summary>
    internal static bool Covered(double x, double z, float reach) => Landmarks.Covered(x, z, reach, Passages.Value, Built.Value, Ground);

    /// <summary>Whether a landmark leaves no room here for a tree, a boulder or a camp.</summary>
    internal static bool Taken(double x, double z, float reach) => Runtime.RideEvents.Runway(x, z) || Landmarks.Taken(x, z, reach, Passages.Value, Built.Value, Ground);
}
