using Godot;
using static System.Math;

namespace Slipcrest.World;

/// <summary>Closest pair on a chassis segment and a triangle, in metres.
/// The closest point can be on the face interior or any of its three
/// edges. A segment through the face needs an explicit signed normal.</summary>
internal struct SurfaceProbe(Vector3 center, Vector3 axis, float reach, float radius, Vector4 best, float lever)
{
    internal Vector4 Hit = best;
    internal float Lever = lever;
    private float _limit = Max(0, radius - best.W);
    internal readonly Vector3 Center => center;
    internal readonly Vector3 Extent => axis.Abs() * reach + Vector3.One * radius;

    private void Take(Vector3 delta, float t)
    {
        float d2 = delta.LengthSquared();
        if (d2 >= _limit * _limit) return;
        _limit = MathF.Sqrt(d2);
        Vector3 normal = _limit > .00001f ? delta / _limit : -axis;
        Hit = new(normal.X, normal.Y, normal.Z, radius - _limit);
        Lever = t;
    }

    private void Edge(Vector3 start, Vector3 side)
    {
        var at = center - start;
        float distance = axis.Dot(at);
        float length2 = side.LengthSquared();
        if (length2 < .00000001f) return;
        float along = side.Dot(at), cross = side.Dot(axis);
        float den = length2 - cross * cross;
        float t = den <= 1e-7f * length2 ? 0 : Clamp((along * cross - length2 * distance) / den, -reach, reach);
        float u = Clamp((along + cross * t) / length2, 0f, 1f);
        t = Clamp(cross * u - distance, -reach, reach);
        Take(at + axis * t - side * u, t);
    }

    internal void Face(Vector3 a, Vector3 b, Vector3 c)
    {
        var ab = b - a;
        var bc = c - b;
        var ca = a - c;
        var normal = ab.Cross(bc);
        float norm = normal.LengthSquared();
        if (norm < 1e-12f) return;
        normal /= MathF.Sqrt(norm);
        float slope = axis.Dot(normal);
        float gap = (center - a).Dot(normal);
        float t = Abs(slope) > 1e-6f ? Clamp(-gap / slope, -reach, reach) : 0;
        float distance = gap + t * slope;
        if (Abs(distance) >= _limit) return;
        var p = center + axis * t;
        if (ab.Cross(p - a).Dot(normal) >= 0 && bc.Cross(p - b).Dot(normal) >= 0 && ca.Cross(p - c).Dot(normal) >= 0)
        {
            // Keep an intersecting chassis on its original side.
            if (Abs(distance) < .00001f)
            {
                if (gap < 0) normal = -normal;
                _limit = 0;
                Hit = new(normal.X, normal.Y, normal.Z, radius);
                Lever = t;
            }
            else Take(normal * distance, t);
            return;
        }
        Edge(a, ab);
        Edge(b, bc);
        Edge(c, ca);
    }
}
