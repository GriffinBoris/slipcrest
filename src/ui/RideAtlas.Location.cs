using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class RideAtlas
{
    // A spawn is a recovery point, not a permanent location label. Use
    // immutable sites for the small proximity query on each camera.
    private readonly record struct Region(Vector2 Center, float Radius, string Name);
    private static readonly Region[] Regions = NamedRegions();

    private static Region[] NamedRegions()
    {
        var regions = new List<Region>();
        for (int i = 0; i < District.SITES.Count; i++)
            regions.Add(new(District.SITES[i].AsVector2(), 107, District.NAMES[i].AsString()));
        for (int i = 0; i < Parks.SITES.Count; i++)
            regions.Add(new(Parks.SITES[i].AsVector2(), i == Parks.WASH ? 205 : 315, Parks.PLACES[i].AsString()));
        for (int i = 0; i < Machine.SITES.Count; i++)
            regions.Add(new(Machine.SITES[i].AsVector2(), 520, Machine.PLACES[i].AsString()));
        return regions.ToArray();
    }

    public string location(RideGame g, int rider)
    {
        if (g.training) return "Tow rescue";
        if (g.@event.kind != RideEvents.FREE) return RideEvents.NAMES[g.@event.kind].AsString();
        if (_runs[rider].Id >= 0) return "Sundial Canyon";
        var at = flat(g.riders[rider].As<Machine>());
        if (at.Y < Coast.Start)
        {
            if (at.DistanceSquaredTo(CoastDrops.Sites[1]) < 178 * 178) return CoastDrops.Names[1];
            if (Coast.Sample(at.X, at.Y).Y < 115) return CoastDrops.Names[0];
            if (at.DistanceSquaredTo(CoastDrops.Sites[2]) < 470 * 470) return CoastDrops.Names[2];
            return "Kestrel Coast";
        }
        var rhythm = at - District.PARK;
        if (Math.Abs(rhythm.X) < 52 && rhythm.Y is >= 0 and < 408) return District.NAMES[2].AsString();
        if (!g.sand.field.Flooded && at.DistanceSquaredTo(Parks.SITES[Parks.WASH].AsVector2()) < 205 * 205)
            return "Eastern parks";
        foreach (var region in Regions)
            if (at.DistanceSquaredTo(region.Center) < region.Radius * region.Radius)
                return region.Name;
        if (g.site == Drops.WILD && at.DistanceSquaredTo(g.wild) < 520 * 520) return "Wild Dunes";
        if (Math.Abs(at.X) < 1870 && at.Y < 2440) return "Sundial Canyon";
        return "Open desert";
    }
}
