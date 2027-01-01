using Godot;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class RideAtlas
{
    // Country between the places, and what one of them covers besides its circle. These
    // anchor the map lettering too. The small ones only show at the middle zoom.
    private static readonly (string Name, Vector2 Center, float Radius)[] Regions =
    [
        ("The Cauldron", new(-1450, 130), 640),
        ("Painted Mesas", new(120, 1700), 720),
        ("High Dunes", new(1480, -120), 760),
        ("Lava Plain", new(-1750, 1240), 430),
        ("Cauldron Slopes", new(-1470, 850), 330),
        ("South Dunes", new(1500, 1250), 380),
        ("Beach Dunes", new(2510, 80), 640),
        ("Fern Swamp", new(-520, -1130), 150),
        ("Fern Woods", new(-640, -760), 420),
        ("North Cones", new(-650, 1010), 220)
    ];

    public string location(RideGame g, int rider)
    {
        if (g.training) return "Tow rescue";
        if (g.@event.kind != RideEvents.FREE) return RideEvents.NAMES[g.@event.kind].AsString();
        if (_runs[rider].Id >= 0) return Trail.All[_runs[rider].Id].Name;
        var at = flat(g.riders[rider].As<Machine>());
        // The Blow and Glass Lake overlap. The nearer one names the ground.
        float near = 1;
        string here = "";
        foreach (ref readonly var place in Places.All)
            if (at.DistanceTo(place.At) / place.Radius is var share && share < near) (near, here) = (share, place.Name);
        if (here != "") return here;
        double inland = Island.Inland(at.X, at.Y);
        if (inland < 0) return inland < -260 ? "Open sea" : "Off the shore";
        foreach (var (name, center, radius) in Regions)
            if (at.DistanceSquaredTo(center) < radius * radius) return name;
        return inland < 90 ? "Island coast" : "Slipcrest Island";
    }
}
