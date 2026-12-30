#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class LifeShapes
{
    /// <summary>Sandstone sculpted by tools/landforms.py around the contact
    /// spheres in DesertMap and Trailside. The importer adds distance levels.</summary>
    private void Landforms()
    {
        var source = GD.Load<PackedScene>("res://assets/ground/landforms.glb").Instantiate();
        foreach (var child in source.FindChildren("*", "MeshInstance3D", true, false))
        {
            var stone = (MeshInstance3D)child;
            stone.Mesh.SurfaceSetMaterial(0, rock);
            library[stone.Name.ToString()] = stone.Mesh;
        }
        source.Free();
    }
}
