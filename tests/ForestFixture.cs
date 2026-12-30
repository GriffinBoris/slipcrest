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
        for (int i = 0; i < count * 2 + 6; ++i)
        {
            result.CreateItem(i);
            result.SetItemMesh(i, i < count * 2 ? StandMeshes.Tree(i % count, i / count) :
                i < count * 2 + 4 ? StandMeshes.Cover(4 + i - count * 2) : StandMeshes.Brush(i == count * 2 + 5));
        }
        return result;
    }
    public bool Clear(Sand sand, Vector2 point, float radius) => sand.soil.Forest.Clear(point, radius);

    public Vector4[] Grove(Sand sand, Vector2I cell)
    {
        var trees = sand.soil.Forest.At(cell);
        return Array.ConvertAll(trees, t => new Vector4(t.Foot.X, t.Foot.Y, t.Foot.Z, t.Radius));
    }

    private readonly WorldContacts _world = new();
    public void Resolve(Machine machine) => _world.Contact(machine.physics, machine.sand.soil);
    public int Resident(Sand sand) => sand.soil.Forest.Count;
    public int CellSize => CoastalForest.Size;
}
