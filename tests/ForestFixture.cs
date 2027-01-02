using Godot;
using Slipcrest.Rendering.Terrain;
using Slipcrest.World;

namespace Slipcrest.Runtime;

public partial class ForestFixture : RefCounted
{
    public static MeshLibrary Forms()
    {
        var result = new MeshLibrary();
        const int count = CoastalForest.Variants;
        for (int i = 0; i < count + 6; ++i)
        {
            result.CreateItem(i);
            result.SetItemMesh(i, i < count ? StandMeshes.Tree(i) :
                i < count + 4 ? StandMeshes.Cover(4 + i - count) : StandMeshes.Brush(i == count + 5));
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
