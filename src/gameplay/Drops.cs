#nullable disable
using Godot;
using Slipcrest.Gameplay;

namespace Slipcrest.Runtime;

public partial class Drops : RefCounted
{
    public const int WILD = 6;

    public static Vector2 scout(Sand sand)
    {
        return DropScout.Scout(sand.soil, sand.world_seed, Machine.SITES[4].AsVector2());
    }
}
