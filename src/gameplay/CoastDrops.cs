using Godot;

namespace Slipcrest.Runtime;

/// <summary>Keep existing drop IDs stable in profiles, records and room
/// invitations. A beach start looks down the strand with surf to the right.</summary>
internal static class CoastDrops
{
    internal const int First = Parks.WashDrop + 1, Count = 3;
    internal static readonly string[] Names = ["Kestrel Beach", "Alder Flats", "Whaleback Dunes"];
    internal static readonly Vector2[] Sites = [new(0, -2562), new(216, -2350), new(-828, -1950)];
    internal static readonly string[] Guide = [
        "Follow the surf to the inlet, or cross the first dune for Alder Flats.",
        "Find the creek in the woods. Low ground holds water and deep mud.",
        "Descend the open sand toward the coast."
    ];
    internal static float Heading(int id) => (id - First) switch
    {
        0 => -1.786f,
        2 => Mathf.Pi,
        _ => 0
    };
    internal static float Heading(Vector2 at) => Heading(First + Array.IndexOf(Sites, at));
    internal static Vector2 Lane(Vector2 at, float angle, float lateral) =>
        at + new Vector2(Mathf.Cos(angle), -Mathf.Sin(angle)) * lateral;
}
