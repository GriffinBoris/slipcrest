using Slipcrest.Simulation.Vehicles;
using Slipcrest.Simulation.Terrain;
using Godot;
using static System.Math;

namespace Slipcrest.World;

// Build a compact collision set only at cell crossings. Selection and deep
// overlap resolution are independent of which meshes are visible to a camera.
public partial class WorldContacts : RefCounted
{
    private readonly record struct Range(Vector2 Center, int First, int End);
    private readonly List<Range> _sites = [];
    private readonly List<Vector4> _rocks = [];

    private Vector2 _garage, _mine;
    private Vector2[] _shops = [], _crushers = [];

    public void District(Vector2 garage, Vector2 mine, Vector2[] shops, Vector2[] crushers)
    {
        _garage = garage;
        _mine = mine;
        _shops = shops;
        _crushers = crushers;
    }

    public Vector2 Obstacle(Vector2 p)
    {
        bool shop = p.DistanceSquaredTo(_garage) < 2209;
        if (!shop && p.DistanceSquaredTo(_mine) > 2209) return default;
        var at = p - (shop ? _garage : _mine);
        var extent = shop ? new Vector2(6.6f, 5.6f) : new Vector2(4.1f, 4.1f);
        foreach (var center in shop ? _shops : _crushers)
        {
            var offset = at - center;
            var overlap = extent - offset.Abs();
            if (Min(overlap.X, overlap.Y) <= 0) continue;
            return overlap.X < overlap.Y ? new(offset.X >= 0 ? overlap.X : -overlap.X, 0)
                : new(0, offset.Y >= 0 ? overlap.Y : -overlap.Y);
        }
        return default;
    }

    public void Contact(VehicleDynamics body, SandSimulation sand)
    {
        var p = body.Position;
        var shove = Obstacle(new(p.X, p.Z));
        if (!shove.IsZeroApprox() && p.Y > sand.Base(p.X, p.Z) + 5) shove = default;
        var hit = Deepest(p, body.Orientation.Z, body.BodyRadius, body.BodyReach, shove);
        float lever = float.NaN;
        if (p.Z is >= CoastalForest.Low and < CoastalForest.High && sand.Coastal)
            hit = sand.Forest.Contact(p, body.Orientation.Z, body.BodyRadius, body.BodyReach, hit, out lever);
        if (sand.Coastal && BluffField.Near(p))
        {
            var query = new SurfaceProbe(p, body.Orientation.Z, (float)body.BodyReach,
                (float)body.BodyRadius, hit, lever);
            BluffField.Contact(ref query);
            hit = query.Hit;
            lever = query.Lever;
        }
        if (hit.W <= 0) return;
        var normal = new Vector3(hit.X, hit.Y, hit.Z);
        if (normal.Y < 0 && p.Y - sand.Base(p.X, p.Z) < 2)
        {
            normal.Y = 0;
            normal = normal.Normalized();
        }
        body.Position += normal * Min(hit.W, 1);
        if (float.IsFinite(lever))
        {
            body.Strike(normal, lever);
            return;
        }
        float speed = -body.Velocity.Dot(normal);
        if (speed <= 0) return;
        body.Velocity += normal * speed * 1.13f;
        if (speed > 2) body.Impact = Max(body.Impact, Min(1, speed * .082));
    }

    public void Clear()
    {
        _sites.Clear();
        _rocks.Clear();
    }

    public void Add(Vector2 center, Vector4[] rocks)
    {
        int first = _rocks.Count;
        _rocks.AddRange(rocks);
        _sites.Add(new(center, first, _rocks.Count));
    }

    public Vector4 Deepest(Vector3 pos, Vector3 axis, double radius, double reach, Vector2 shove)
    {
        var eye = new Vector2(pos.X, pos.Z);
        double depth = shove.Length();
        var normal = new Vector3(shove.X, 0, shove.Y).Normalized();
        foreach (var site in _sites)
        {
            if (eye.DistanceSquaredTo(site.Center) > 3600) continue;
            for (int i = site.First; i < site.End; i++)
            {
                var stone = _rocks[i];
                var offset = pos - new Vector3(stone.X, stone.Y, stone.Z);
                double limit = stone.W + radius;
                if (offset.LengthSquared() > (limit + reach) * (limit + reach)) continue;
                offset -= axis * (float)Clamp(offset.Dot(axis), -reach, reach);
                double overlap = limit - offset.Length();
                if (overlap <= depth) continue;
                depth = overlap;
                normal = offset.LengthSquared() > .00001 ? offset.Normalized() : -axis;
            }
        }
        return new(normal.X, normal.Y, normal.Z, (float)depth);
    }
}
