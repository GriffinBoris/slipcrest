using Godot;
using Slipcrest.World;

namespace Slipcrest.Runtime;

internal static class CoastalBluffs
{
    private static ShaderMaterial Rock(int id, Texture2D bed)
    {
        string stone = $"{BluffField.Directory}rock{id}_";
        var material = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/bluff.gdshader") };
        material.SetShaderParameter("rock_colour", GD.Load<Texture2D>(stone + "diff.jpg"));
        material.SetShaderParameter("rock_relief", GD.Load<Texture2D>(stone + "nor_gl.jpg"));
        material.SetShaderParameter("cavities", GD.Load<Texture2D>(stone + "arm.jpg"));
        material.SetShaderParameter("shelf", bed);
        material.SetShaderParameter("estuary_map", GroundMaterial.COAST);
        return material;
    }

    internal static Node3D Build(Texture2D bed)
    {
        var ledges = BluffField.Landforms();
        var high = Rock(1, bed);
        var low = Rock(4, bed);
        foreach (Node child in ledges.GetChildren())
        {
            if (child is not MeshInstance3D model) continue;
            model.MaterialOverride = model.Name.ToString().StartsWith("Cliff1_", StringComparison.Ordinal) ? high : low;
            model.VisibilityRangeEnd = 920;
            model.VisibilityRangeEndMargin = 54;
        }
        var crests = GD.Load<PackedScene>(BluffField.Directory + "reefs.glb").Instantiate<Node3D>();
        var ridge = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/reef.gdshader") };
        ridge.SetShaderParameter("estuary_map", GroundMaterial.COAST);
        foreach (Node child in crests.GetChildren())
            if (child is MeshInstance3D model)
            {
                model.MaterialOverride = ridge;
                model.VisibilityRangeEnd = 1820;
            }
        ledges.AddChild(crests);
        return ledges;
    }
}
