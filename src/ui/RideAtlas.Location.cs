using Godot;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class RideAtlas
{
    // Country between the places. These anchor the map lettering too. The small
    // ones only show at the middle zoom.
    private static readonly (string Name, Vector2 Center, float Radius)[] Regions =
    [
        ("The Cauldron", new(-1450, 130), 640),
        ("Painted Mesas", new(120, 1700), 720),
        ("High Dunes", new(1480, -120), 760),
        ("Lava Plain", new(-1750, 1240), 430),
        ("South Dunes", new(1500, 1250), 380),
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
        var shore = Island.Shore(at.X, at.Y);
        if (shore.X < 0) return shore.X < -260 ? "Open sea" : "Off the shore";
        foreach (var (name, center, radius) in Regions)
            if (at.DistanceSquaredTo(center) < radius * radius) return name;
        return shore.X < 90 ? "Island coast" : "Slipcrest Island";
    }
}
