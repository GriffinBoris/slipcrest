using Godot;

namespace Slipcrest.Simulation.Terrain;

// Stable identity for the renderer and save stream. A sliding front carries
// momentum only. All transported sand stays in the terrain grid.
public partial class Slough : RefCounted
{
    public Vector2 position { get; set; }
    public Vector2 direction { get; set; }
    public double speed { get; set; }
    public double strength { get; set; }
    public double width { get; set; }
    public double age { get; set; }
    public double last { get; set; }
    public double duration { get; set; }
    public double transport { get; set; }
    public bool undercut { get; set; }
}
