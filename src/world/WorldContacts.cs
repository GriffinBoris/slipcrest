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

    public void Contact(VehicleDynamics body, SandSimulation sand)
    {
        var p = body.Position;
        var hit = Deepest(p, body.Orientation.Z, body.BodyRadius, body.BodyReach);
        float lever = float.NaN;
        if (sand.Field != null)
            hit = sand.Forest.Contact(p, body.Orientation.Z, body.BodyRadius, body.BodyReach, hit, out lever);
        if (sand.Field is { } ground)
        {
            Groundwork.Solids.Contact(p, body.Orientation.Z, (float)body.BodyRadius, (float)body.BodyReach, ref hit, ref lever);
            Groundwork.Passage(p.X, p.Z)?.Contact(p, body.Orientation.Z, (float)body.BodyRadius, (float)body.BodyReach, ground.Base(p.X, p.Z), ref hit, ref lever);
        }
        // A passage has its own walls.
        if (sand.Field is { } field && !sand.Under(p.X, p.Z, p.Y))
        {
            var query = new SurfaceProbe(p, body.Orientation.Z, (float)body.BodyReach,
                (float)body.BodyRadius, hit, lever);
            field.Contact(ref query);
            hit = query.Hit;
            lever = query.Lever;
        }
        if (hit.W <= 0) return;
        var normal = new Vector3(hit.X, hit.Y, hit.Z);
        if (normal.Y < 0 && p.Y - sand.Base(p.X, p.Z, p.Y) < 2)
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

    public Vector4 Deepest(Vector3 pos, Vector3 axis, double radius, double reach)
    {
        var eye = new Vector2(pos.X, pos.Z);
        double depth = 0;
        var normal = Vector3.Zero;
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
