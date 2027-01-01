using Godot;

namespace Slipcrest.Runtime;

internal readonly record struct Place(int Id, string Name, Vector2 At, float Heading, string Guide, float Radius,
    bool Camp = false, bool Herd = false, bool Balloon = false, bool Dust = false);

internal static class Places
{
    // IDs persist in profiles, camps and invitations. Never recycle a retired ID:
    // 0 to 22 belonged to the desert and lead to the first place.
    internal const int Beach = 23, Blow = 24, Lake = 25, Key = 26, Flats = 27, River = 28, Cauldron = 29,
        Battery = 30, Reach = 31, Salt = 32, Slots = 33, Field = 34, Ash = 35, Pit = 36, Swamp = 37, Rim = 38, Quarry = 39, Tamarind = 40, Mine = 41, Plane = 42, Bars = 43;
    /// <summary>What a room tells the public relay, which only knows the first IDs.</summary>
    internal const int Relay = 2;
    internal const float Half = 4096;

    private static readonly Place[] Table =
    [
        new(Beach, "Long Beach", new(2913, 134), 0, "Run the wet sand to the wreck, then climb into the dunes.", 260, true),
        new(Blow, "The Blow", new(1414, -188), -1.5f, "Climb the high dunes. The land drops away behind every crest.", 520, Dust: true),
        new(Lake, "Glass Lake", new(1128, -420), Mathf.Pi, "Follow the white shore under the trees.", 270, true, true),
        new(Key, "Lantern Key", new(1999, -2202), 2.25f, "Cross the sandbar to the lighthouse while the tide is low.", 380),
        new(Flats, "Heron Flats", new(-60, -1038), Mathf.Pi, "Soft mud beside a still bay. Keep rolling or sink to the axles.", 330, true, true),
        new(River, "Fern River", new(-357, -717), -.37f, "Ride up the stream through the wet woods.", 260, Herd: true),
        new(Cauldron, "The Cauldron", new(-1339, 317), 2.62f, "A black beach inside a volcano. The sea comes in from the west.", 420),
        new(Battery, "Battery Point", new(-2161, -879), Mathf.Pi, "Look for the old guns along the cliffs.", 330, true),
        new(Reach, "Blackreach", new(-2165, 1514), -1.57f, "Pick a way down the broken lava to the surf.", 380),
        new(Salt, "Old Saltworks", new(-1241, 1840), -.5f, "Flat out between the pans. Salt grips until it gets wet.", 330, true, Dust: true),
        new(Slots, "Painted Slots", new(433, 1136), 0, "Find a canyon through the mesas to the south coast.", 420, Balloon: true),
        new(Field, "Kite Field", new(57, 675), 0, "Use the old airstrip, or take a track in any direction.", 330, true, true, true),
        new(Ash, "Ash Dunes", new(-1412, 1198), -1.57f, "Black sand on the lava plain. It drifts like the gold.", 260, Dust: true),
        new(Pit, "Gravel Pit", new(-42, 451), -1.57f, "Ride the loop, jump the tables, then try the walls.", 200),
        new(Swamp, "Fern Swamp", new(-168, -1061), -2.62f, "Stay on the grassy backs, or find out how deep it gets.", 260),
        new(Rim, "Cauldron Rim", new(-1344, 684), 0, "Three ways lead down to the sea. Change over wherever they meet.", 130),
        new(Quarry, "Stone Quarry", new(-519, 787), -2.51f, "Wind down to the flooded pit, or jump into it from a bench.", 190),
        new(Tamarind, "The Tamarind", new(1408, 1202.5f), 1.23f, "Ride up a drift onto her deck. Storms move the sand around her.", 210, Dust: true),
        new(Mine, "Black Spur Mine", new(-881, 1109), -.25f, "Ride on to the roofs from the hill, and jump from shed to shed.", 190, Dust: true),
        new(Plane, "Lost Plane", new(-921, -1058.3f), -2.094f, "Hop the logs up the lane it tore. Ride through the hull, then jump off the wing.", 150),
        new(Bars, "Heron Bars", new(-764, -1424), 1.73f, "Go flat out and skim from bar to bar. Slow down and you sink.", 200)
    ];

    internal static ReadOnlySpan<Place> All => Table;
    internal static bool Contains(Vector2 point) => Mathf.Abs(point.X) < Half - 6 && Mathf.Abs(point.Y) < Half - 6;

    internal static bool Has(int id) => Get(id).Id == id;

    internal static Place Get(int id)
    {
        foreach (ref readonly var place in All)
            if (place.Id == id) return place;
        return Table[0];
    }

    internal static int Next(int site, int step, bool marked)
    {
        int i = site == RideGame.MARKED ? Table.Length : 0;
        for (int j = 0; j < Table.Length; j++)
            if (Table[j].Id == site) i = j;
        i = Mathf.PosMod(i + step, Table.Length + (marked ? 1 : 0));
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
