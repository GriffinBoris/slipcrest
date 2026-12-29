using Godot;

namespace Slipcrest.Runtime;

/// <summary>Keep existing drop IDs stable in profiles, records and room
/// invitations. A beach start looks down the strand with surf to the right.</summary>
internal static class CoastDrops
{
    internal const int Gateway = 2; // Razorback, supported by the original directory.
    internal const int First = Parks.WashDrop + 1, Count = 3;
    internal static readonly string[] Names = ["Kestrel Beach", "Alder Flats", "Whaleback Dunes"];
    internal static readonly Vector2[] Sites = [new(0, -2562), new(216, -2350), new(-828, -1950)];
    internal static readonly string[] Guide = [
        "Follow the surf to the inlet, or cross the first dune for Alder Flats.",
        "Find the creek in the woods. Low ground holds water and deep mud.",
        "Descend the open sand toward the coast."
    ];
    internal static string Description(int site) => Contains(site) ? Guide[site - First] : site switch
    {
        Parks.WashDrop => "Cross both channels or follow the dry bank around the wash.",
        0 => "Follow the orange trail posts, or choose Kestrel Beach for the ocean.",
        _ => "Find surf at Kestrel Beach and wooded mud at Alder Flats."
    };

    internal static bool Contains(int site) => site >= First && site < First + Count;

    // One order for Ride setup and the multiplayer drop selector. A saved
    // personal mark and local-only water are omitted in normal rooms.
    private static readonly int[] Order = [0, .. Enumerable.Range(First, Count),
        .. Enumerable.Range(1, Drops.WILD), .. Enumerable.Range(RideGame.PARK_START, Parks.WASH + 1), RideGame.MARKED];
    internal static int Next(int site, int step, bool marked, bool wash)
    {
        int i = Math.Max(0, Array.IndexOf(Order, site));
        do i = Mathf.PosMod(i + step, Order.Length);
        while ((!marked && Order[i] == RideGame.MARKED) || (!wash && Order[i] == Parks.WashDrop));
        return Order[i];
    }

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
