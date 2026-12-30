using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;
using static System.Math;

namespace Slipcrest.Rendering.Terrain;

/// <summary>Cuts the tunnels and shafts of the nearest landmark out of the drawn
/// ground. A shader that may discard costs more on tiled graphics cards, so the
/// ground only wears it near a hole.</summary>
internal sealed class Holes
{
    // From here on a hole is a few pixels wide.
    private const float Near = 520;
    private const double Texel = .25;
    private static readonly StringName Map = "hole_map", Frame = "hole_frame";
    private static readonly Lazy<(Rect2 Bounds, ImageTexture Map)[]> Maps = new(() => [.. Groundwork.Dug.Where(passage => passage.Holes.Length > 0).Select(Draw)]);
    private static Shader? _whole, _cut;
    private int _shown = -1;

    /// <summary>The distance to the nearest edge up to a metre either way.</summary>
    private static (Rect2, ImageTexture) Draw(Passage passage)
    {
        var bounds = passage.Bounds.Grow(1);
        int wide = (int)Ceiling(bounds.Size.X / Texel), deep = (int)Ceiling(bounds.Size.Y / Texel);
        bounds.Size = new((float)(wide * Texel), (float)(deep * Texel));
        var data = new byte[wide * deep];
        Parallel.For(0, deep, row =>
        {
            for (int i = 0; i < wide; i++)
            {
                double x = bounds.Position.X + (i + .5) * Texel, z = bounds.Position.Y + (row + .5) * Texel, edge = 1;
                foreach (ref readonly var hole in passage.Holes.AsSpan()) edge = Min(edge, hole.Edge(x, z));
                data[i + row * wide] = (byte)Round((Max(edge, -1) + 1) * 127.5);
            }
        });
        using var image = Image.CreateFromData(wide, deep, false, Image.Format.R8, data);
        return (bounds, ImageTexture.CreateFromImage(image));
    }

    internal static void Prepare() => _ = Maps.Value;

    internal void Sync(Runtime.GroundMesh ground, ShaderMaterial material, Vector2 at)
    {
        int nearest = -1;
        float least = Near;
        for (int i = 0; i < Maps.Value.Length; i++)
        {
            var bounds = Maps.Value[i].Bounds;
            float far = at.DistanceTo(at.Clamp(bounds.Position, bounds.End));
            if (far < least) (nearest, least) = (i, far);
        }
        if (nearest == _shown) return;
        _shown = nearest;
        _whole ??= material.Shader;
        _cut ??= new Shader { Code = _whole.Code.Replace("void fragment(){", "#define CUT\nvoid fragment(){") };
        material.Shader = nearest < 0 ? _whole : _cut;
        if (nearest < 0)
        {
            ground.bind_surface(Frame, Vector4.Zero);
            Landmarks.Relic.SetShaderParameter(Frame, Vector4.Zero);
            return;
        }
        var (area, map) = Maps.Value[nearest];
        var frame = new Vector4(area.Position.X, area.Position.Y, 1 / area.Size.X, 1 / area.Size.Y);
        ground.bind_surface(Map, map);
        ground.bind_surface(Frame, frame);
        // Walls in an opening have no soil against them.
        Landmarks.Relic.SetShaderParameter(Map, map);
        Landmarks.Relic.SetShaderParameter(Frame, frame);
    }
}
