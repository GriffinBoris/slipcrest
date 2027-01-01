#nullable disable
using Godot;

namespace Slipcrest.Runtime;

internal static class GroundMaterial
{
    // Imported independently per layer to avoid mip bleed. Share these resources
    // across every rider, including both halves of a local split-screen game.
    public static readonly TextureLayered AGGREGATE = GD.Load<TextureLayered>("res://assets/ground/aggregate.png");
    public static readonly TextureLayered RELIEF = GD.Load<TextureLayered>("res://assets/ground/relief.png");
    public static readonly TextureLayered COAST = GD.Load<TextureLayered>("res://assets/ground/coast.png");
    private static readonly Texture2D Hollows = GD.Load<Texture2D>("res://assets/ground/hollows.png");
    private static readonly Texture2D Clods = GD.Load<Texture2D>("res://assets/ground/clods.png");
    private static readonly Texture2D Drifts = GD.Load<Texture2D>("res://assets/sand/drifts.png");
    private static readonly Texture2D Slides = GD.Load<Texture2D>("res://assets/sand/slides.png");
    // Load the small, shared shader programs with the rest of the terrain.
    internal static readonly ShaderMaterial Branches = new() { Shader = GD.Load<Shader>("res://shaders/woodland.gdshader") };
    internal static void Rock(ShaderMaterial material)
    {
        material.SetShaderParameter("aggregate_map", AGGREGATE);
        material.SetShaderParameter("relief_map", RELIEF);
    }

    internal static void Lumps(ShaderMaterial material)
    {
        material.SetShaderParameter("hollow_map", Hollows);
        material.SetShaderParameter("clod_map", Clods);
    }

    internal static void Ground(ShaderMaterial material)
    {
        Rock(material);
        Lumps(material);
        material.SetShaderParameter("drift_map", Drifts);
        material.SetShaderParameter("slide_map", Slides);
    }
}
