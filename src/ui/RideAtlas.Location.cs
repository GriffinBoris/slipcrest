using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class RideAtlas
{
    // The centers also anchor the map lettering. Smaller features are
    // readable at the middle zoom, with the large rims on the overview.
    private static readonly (string Name, Vector2 Center, float Radius)[] Plateaus =
    [
        ("Sunset Mesa", new(-1530, -546), 407),
        ("West Rim", new(-1580, 856), 418),
        ("South Table", new(-324, 1750), 405),
        ("Star Mesa", new(865, 1550), 320),
        ("Gate West", new(-190, 650), 135),
        ("Gate East", new(210, 700), 170),
        ("Juniper Bench", new(737, 972), 195),
        ("Ore Ridge", new(779, 276), 135),
        ("North Ridge", new(-127, -848), 251),
        ("Copper Butte", new(-690, -187), 143),
        ("Mirage Butte", new(1790, -667), 93),
        ("The Anvil", new(949, -507), 65)
    ];

    public string location(RideGame g, int rider)
    {
        if (g.training) return "Tow rescue";
        if (g.@event.kind != RideEvents.FREE) return RideEvents.NAMES[g.@event.kind].AsString();
        if (_runs[rider].Id >= 0) return "Sundial Canyon";
        var at = flat(g.riders[rider].As<Machine>());
        if (TerrainField.Playa(at.X, at.Y) > .25) return at.X > 700 ? Places.Get(Places.Mirage).Name : "Lost Lake";
        var rhythm = at - District.PARK;
        if (Math.Abs(rhythm.X) < 52 && rhythm.Y is >= 0 and < 408) return Places.Get(Places.Six).Name;
        foreach (ref readonly var place in Places.All)
            if (at.DistanceSquaredTo(place.At) < place.Radius * place.Radius) return place.Name;
        if (at.Y < Coast.Start) return Coast.Sample(at.X, at.Y).Y < 115 ? Places.Get(Places.Beach).Name : "Kestrel Coast";
        foreach (var (name, center, radius) in Plateaus)
            if (at.DistanceSquaredTo(center) < radius * radius) return name;
        if (Places.Contains(at) && (at.X > 1350 && at.Y > 400 || at.Y > 2200)) return Places.Get(Places.Sea).Name;
        if (Math.Abs(at.X) < 1870 && at.Y < 2440) return "Sundial Canyon";
        return "Open desert";
    }
}
