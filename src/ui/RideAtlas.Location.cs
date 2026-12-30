using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class RideAtlas
{
    public string location(RideGame g, int rider)
    {
        if (g.training) return "Tow rescue";
        if (g.@event.kind != RideEvents.FREE) return RideEvents.NAMES[g.@event.kind].AsString();
        if (_runs[rider].Id >= 0) return "Sundial Canyon";
        var at = flat(g.riders[rider].As<Machine>());
        var strip = at - Places.Get(Places.Mirage).At;
        if (Math.Abs(strip.X) < 200 && strip.Y is > -100 and < 1200) return Places.Get(Places.Mirage).Name;
        var rhythm = at - District.PARK;
        if (Math.Abs(rhythm.X) < 52 && rhythm.Y is >= 0 and < 408) return Places.Get(Places.Six).Name;
        foreach (ref readonly var place in Places.All)
            if (at.DistanceSquaredTo(place.At) < place.Radius * place.Radius) return place.Name;
        if (at.Y < Coast.Start) return Coast.Sample(at.X, at.Y).Y < 115 ? Places.Get(Places.Beach).Name : "Kestrel Coast";
        if (Math.Abs(at.X) < 1870 && at.Y < 2440) return "Sundial Canyon";
        return "Open desert";
    }
}
