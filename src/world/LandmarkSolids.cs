using Godot;
using static System.MathF;

namespace Slipcrest.World;

/// <summary>The solid parts of every landmark against the capsule of a machine. Each
/// is a box grown by a radius. Squares of the map list what stands in them.</summary>
internal sealed class LandmarkSolids
{
    internal readonly record struct Block(Vector3 At, Basis Turn, Vector3 Half, float Radius)
    {
        internal float Reach => Half.Length() + Radius;
    }

    private const float Cell = 8;
    private readonly List<Block> _blocks = [];
    private Dictionary<(int, int), int[]> _squares = [];
    // The widest a machine reaches from its middle, which the squares allow for.
    private const float Margin = 3;

    internal IReadOnlyList<Block> Blocks => _blocks;

    internal void Add(in LandmarkModel.Solid solid, Transform3D pose)
    {
        float scale = pose.Basis.Column0.Length();
        _blocks.Add(new(pose * solid.At, (pose.Basis * solid.Turn).Orthonormalized(), solid.Half * scale, solid.Radius * scale));
    }

    internal void Add(in Block block) => _blocks.Add(block);

    /// <summary>Sort the solids into squares once all of them stand.</summary>
    internal void Settle()
    {
        var squares = new Dictionary<(int, int), List<int>>();
        for (int i = 0; i < _blocks.Count; i++)
        {
            var block = _blocks[i];
            // The box around the turned box.
            var wide = block.Turn.Column0.Abs() * block.Half.X + block.Turn.Column1.Abs() * block.Half.Y + block.Turn.Column2.Abs() * block.Half.Z
                + Vector3.One * (block.Radius + Margin);
            for (int z = Square(block.At.Z - wide.Z); z <= Square(block.At.Z + wide.Z); z++)
                for (int x = Square(block.At.X - wide.X); x <= Square(block.At.X + wide.X); x++)
                {
                    if (!squares.TryGetValue((x, z), out var list)) squares.Add((x, z), list = []);
                    list.Add(i);
                }
        }
        _squares = squares.ToDictionary(entry => entry.Key, entry => entry.Value.ToArray());
    }

    /// <summary>Whether a solid stands within so many metres. A reach beyond the
    /// margin of the squares may miss some.</summary>
    internal bool Near(Vector3 at, float reach)
    {
        if (!_squares.TryGetValue((Square(at.X), Square(at.Z)), out var near)) return false;
        foreach (int i in near)
        {
            var block = _blocks[i];
            var p = (at - block.At) * block.Turn;
            float limit = block.Radius + reach;
            if (p.DistanceSquaredTo(p.Clamp(-block.Half, block.Half)) < limit * limit) return true;
        }
        return false;
    }

    /// <summary>How far a ball gets on a straight way before it meets a solid, as a share
    /// of it. What it already touches may not come nearer. Posts and rails are too thin
    /// to hide anything.</summary>
    internal float Sight(Vector3 from, Vector3 to, float radius)
    {
        const float thin = .35f;
        var way = (to - from) / 2;
        int steps = 1 + (int)(way.Length() * 2 / (Margin - radius));
        float free = 1;
        for (int step = 0; step <= steps; step++)
        {
            var at = from.Lerp(to, (float)step / steps);
            if (!_squares.TryGetValue((Square(at.X), Square(at.Z)), out var near)) continue;
            foreach (int i in near)
            {
                var block = _blocks[i];
                var half = block.Half;
                if (Max(Min(half.X, half.Y), Min(Max(half.X, half.Y), half.Z)) + block.Radius < thin) continue;
                Vector3 p = (from + way - block.At) * block.Turn, d = way * block.Turn;
                float Gap(float t)
                {
                    var q = p + d * t;
                    return (q - q.Clamp(-half, half)).Length();
                }
                float limit = Min(block.Radius + radius, Gap(-1)) - .01f, blocked = Nearest(p, d, half, 1), clear = -1;
                if (Gap(blocked) >= limit) continue;
                for (int k = 0; k < 12; k++)
                {
                    float middle = (clear + blocked) / 2;
                    if (Gap(middle) < limit) blocked = middle;
                    else clear = middle;
                }
                free = Min(free, (clear + 1) / 2);
            }
        }
        return free;
    }

    private static int Square(float at) => (int)Floor(at / Cell);

    /// <summary>Deepen a contact if a solid overlaps the capsule by more. Lever is the
    /// place along the axis.</summary>
    internal void Contact(Vector3 center, Vector3 axis, float radius, float reach, ref Vector4 hit, ref float lever)
    {
        if (!_squares.TryGetValue((Square(center.X), Square(center.Z)), out var near)) return;
        foreach (int i in near)
        {
            var block = _blocks[i];
            var offset = center - block.At;
            float limit = radius + block.Radius, far = block.Reach + radius + reach;
            if (offset.LengthSquared() >= far * far) continue;
            // In the frame of the box the capsule is a segment.
            Vector3 p = offset * block.Turn, d = axis * block.Turn, half = block.Half;
            float t = Nearest(p, d, half, reach);
            var q = p + d * t;
            var out_ = q - q.Clamp(-half, half);
            float gap = out_.Length();
            if (gap < 1e-4f)
            {
                // The segment passes through the core. Leave by the nearest face.
                t = 0;
                var room = half + d.Abs() * reach - p.Abs();
                out_ = room.X <= room.Y && room.X <= room.Z ? new(p.X >= 0 ? 1 : -1, 0, 0)
                    : room.Y <= room.Z ? new(0, p.Y >= 0 ? 1 : -1, 0) : new(0, 0, p.Z >= 0 ? 1 : -1);
                gap = -Max(0, Min(room.X, Min(room.Y, room.Z)));
            }
            else out_ /= gap;
            if (limit - gap <= hit.W) continue;
            var normal = block.Turn * out_;
            hit = new(normal.X, normal.Y, normal.Z, limit - gap);
            lever = t;
        }
    }

    // The distance to a box is convex along a line, so halving by the golden ratio
    // finds the nearest point in the same steps on every machine.
    private static float Nearest(Vector3 p, Vector3 d, Vector3 half, float reach)
    {
        const float share = .618034f;
        float Far(float t)
        {
            var q = p + d * t;
            return (q - q.Clamp(-half, half)).LengthSquared();
        }
        float a = -reach, b = reach, u = b - share * (b - a), v = a + share * (b - a), fu = Far(u), fv = Far(v);
        for (int i = 0; i < 14; i++)
            // Where both are as near, stay around the middle.
            if (fu < fv || fu == fv && Abs(u) < Abs(v))
            {
                (b, v, fv) = (v, u, fu);
                u = b - share * (b - a);
                fu = Far(u);
            }
            else
            {
                (a, u, fu) = (u, v, fv);
                v = a + share * (b - a);
                fv = Far(v);
            }
        return (a + b) * .5f;
    }
}
