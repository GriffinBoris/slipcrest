using Godot;
using Slipcrest.Rendering.Terrain;
using Slipcrest.World;

namespace Slipcrest.Runtime;

public partial class ForestFixture : RefCounted
{
    /// <summary>In the order that ForestView and Deadfall count on.</summary>
    public static MeshLibrary Forms()
    {
        ArrayMesh[] forms =
        [
            .. Enumerable.Range(0, CoastalForest.Variants).Select(i => StandMeshes.Tree(i)),
            .. Enumerable.Range(4, 4).Select(StandMeshes.Cover), StandMeshes.Brush(false), StandMeshes.Brush(true),
            .. Enumerable.Range(0, CoastalForest.Variants).Select(i => StandMeshes.Tree(i, true)),
            StandMeshes.Break(true), StandMeshes.Break(false), StandMeshes.Wedge(), StandMeshes.Splinter(), StandMeshes.Twig(true), StandMeshes.Twig(false)
        ];
        var result = new MeshLibrary();
        for (int i = 0; i < forms.Length; i++)
        {
            result.CreateItem(i);
            result.SetItemMesh(i, forms[i]);
        }
        return result;
    }
    public bool Clear(Vector2 point, float radius) => Groundwork.Forest.Clear(point, radius);

    /// <summary>The foot of every tree of a cell, and the radius of its trunk.</summary>
    public Vector4[] Grove(Vector2I cell) =>
        Array.ConvertAll(Groundwork.Forest.At(cell).ToArray(), t => new Vector4(t.Foot.X, t.Foot.Y, t.Foot.Z, t.Trunk.Radius));

    private readonly WorldContacts _world = new();
    public void Resolve(Machine machine) => _world.Contact(machine.physics, machine.sand.soil);
    /// <summary>Lay round stones in the way: where their middle is, and their radius.</summary>
    public void Lay(Vector2 at, Vector4[] stones) => _world.Add(at, stones);
    public int CellSize => CoastalForest.Size;
}
