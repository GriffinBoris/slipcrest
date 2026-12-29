using Godot;

namespace Slipcrest.Rendering.Vehicles;

/// <summary>Opaque moving parts share a reduced, single-surface shadow mesh
/// per shape. Deforming tyres still use their live contact shader.</summary>
internal static class VehicleShadows
{
    private static readonly Dictionary<string, Mesh> Shapes = Load();

    private static Dictionary<string, Mesh> Load()
    {
        var shapes = new Dictionary<string, Mesh>();
        var scene = GD.Load<PackedScene>("res://assets/rides/shadows.glb");
        var root = scene.Instantiate();
        foreach (MeshInstance3D shape in root.FindChildren("*", "MeshInstance3D", true, false))
            shapes.Add(shape.Name, shape.Mesh);
        root.Free();
        return shapes;
    }

    public static void Mount(MeshInstance3D part)
    {
        if (part.CastShadow != GeometryInstance3D.ShadowCastingSetting.On ||
            !Shapes.TryGetValue(part.Name, out var mesh)) return;

        // Child inherits the exact local frame, including a rider released
        // from the chassis or a suspension component scrubbed in replay.
        var depth = new MeshInstance3D
        {
            Name = "Silhouette",
            Mesh = mesh,
            Layers = part.Layers,
            CastShadow = GeometryInstance3D.ShadowCastingSetting.ShadowsOnly,
        };
        part.CastShadow = GeometryInstance3D.ShadowCastingSetting.Off;
        part.AddChild(depth, false, Node.InternalMode.Back);
    }
}
