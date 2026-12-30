using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

internal readonly record struct Place(int Id, string Name, Vector2 At, float Heading, string Guide,
    float Radius, int Landmark, Vector2 Offset, bool Herd = false, bool Balloon = false, bool Dust = false);

internal static class Places
{
    // IDs persist in profiles, camps and invitations. Never recycle a retired ID.
    internal const int Launch = 0, Sea = 1, Razor = 2, Divide = 4, Pass = 5,
        Heron = 14, Beach = 15, Alder = 16, Whale = 17, Mirage = 18, Wells = 19, Six = 20, Iron = 21, Whetstone = 22;

    private static readonly Place[] Table =
    [
        new(Launch, "Launch Valley", Vector2.Zero, 0, "Follow the orange posts through the arch or ride straight over the jumps.",
            300, DesertMap.ARCH, Slipcrest.Gameplay.SundialTrail.All[0].At(53), true, true, true),
        new(Beach, "Kestrel Beach", new(0, -2563), -1.786f, "Follow the surf to the inlet, or cross the first dune for Alder Flats.",
            160, DesertMap.CAMP, new(-96, 74)),
        new(Alder, "Alder Flats", new(216, -2350), 0, "Find the creek in the woods. Low ground holds water and deep mud.",
            220, DesertMap.STEPPE, new(58, 92), true),
        new(Whale, "Whaleback Dunes", new(-828, -1950), Mathf.Pi, "Descend the open sand toward the coast.",
            470, DesertMap.SCREE, new(-66, -96), Dust: true),
        new(Wells, "Copper Wells", District.GARAGE - new Vector2(0, 38), 0, "Service your vehicle in the center of town.",
            107, DesertMap.GROVE, new(-71, 89), true),
        new(Iron, "Iron Cut", District.MINE - new Vector2(0, 42), 0, "Pass through the ore yard to reach Iron Gulch.",
            107, DesertMap.SCREE, new(94, 91), Dust: true),
        new(Six, "Six Pack", District.PARK + Vector2.Down, 0, "Line up with the flags and link six jumps.",
            107, DesertMap.CAMP, new(66, 74), Balloon: true),
        new(Pass, "Star Pass", new(44, 1148), 0, "Choose a trail between the mesas or head south to the tablelands.",
            310, DesertMap.CAMP, new(71, 10), true, true),
        new(Sea, "The Great Sea", new(1130, 928), 0, "Head east for long lines through open dunes.",
            380, DesertMap.STEPPE, new(103, 55), true, Dust: true),
        new(Razor, "Razorback", new(-828, -1105), 0, "Follow the ridge trail around the old lake.",
            360, DesertMap.NEEDLES, new(60, 87), Dust: true),
        new(Divide, "High Divide", new(-955, 1018), 0, "Take Sunset Rim along the western plateau.",
            390, DesertMap.CAMP, new(-70, 84), Balloon: true),
        new(Whetstone, "Whetstone Mesa", new(-1441, 962), 0, "Climb the stepped butte, thread the fins, or take the rock tongue down to Red Bluff.",
            300, DesertMap.SCREE, new(26, -8)),
        new(Mirage, "Mirage Flats", new(1330, -1180), 0, "Run the standing half mile south across the salt pan.",
            200, DesertMap.SCREE, new(-191, -47), Dust: true),
        new(Heron, "Heron Wash", new(Wash.X, Wash.Z - 78), 0, "Cross both channels or follow the dry bank around the wash.",
            225, DesertMap.GROVE, new(-161, 40), true)
    ];

    internal static ReadOnlySpan<Place> All => Table;
    internal static bool Contains(Vector2 point) =>
        point.X is >= -2046 and <= 2046 && point.Y is >= -3072 and <= 2556;

    internal static Place Get(int id)
    {
        foreach (ref readonly var place in All)
            if (place.Id == id) return place;
        return Table[0];
    }

    internal static int Next(int site, int step, bool marked, bool wash)
    {
        int count = Table.Length + (marked ? 1 : 0);
        int i = site == RideGame.MARKED ? Table.Length : 0;
        for (int j = 0; j < Table.Length; j++)
            if (Table[j].Id == site) i = j;
        do i = Mathf.PosMod(i + step, count);
        while (!wash && i < Table.Length && Table[i].Id == Heron);
        return i == Table.Length ? RideGame.MARKED : Table[i].Id;
    }

    internal static float Heading(Vector2 at)
    {
        foreach (ref readonly var place in All)
            if (place.At == at) return place.Heading;
        return 0;
    }

    internal static Vector2 Lane(Vector2 at, float angle, float lateral) =>
        at + new Vector2(Mathf.Cos(angle), -Mathf.Sin(angle)) * lateral;
}
