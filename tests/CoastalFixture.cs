using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class CoastalFixture : RefCounted
{
    public int RoomStart(FriendLink link, int site) => link.Launch(site);
    public double Depth(Sand sand, Vector2 p) => sand.soil.Water(p.X, p.Y, sand.height(p.X, p.Y)).Depth;
    public double Level(Vector2 p, double t) => Surf.Level(p.X, p.Y, t);
    public Vector2 MaterialAt(Vector2 p) => Coast.Sample(p.X, p.Y);
}
