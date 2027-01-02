using System.Runtime.InteropServices;
using Godot;
using static System.MathF;

namespace Slipcrest.World;

/// <summary>The solid parts of every landmark and of all that lies about. Each is a box
/// grown by a radius. Squares of the map list what stands in them.</summary>
internal sealed class LandmarkSolids
{
    /// <summary>Loose is the number of the body it belongs to, and below zero for what stays
    /// where it is.</summary>
    internal readonly record struct Block(Vector3 At, Basis Turn, Vector3 Half, float Radius, int Loose = -1)
    {
        internal float Reach => Half.Length() + Radius;

        /// <summary>How deep a wheel overlaps it and the way out. Round is the radius of
        /// its shoulder. Negative while both are apart.</summary>
        internal float Meet(Vector3 hub, Vector3 axle, float radius, float wide, float round, out Vector3 normal)
        {
            // In the frame of the box the wheel is a flat drum grown by its shoulder.
            Vector3 c = (hub - At) * Turn, a = axle * Turn, q = c.Clamp(-Half, Half), out_ = default;
            float core = radius - round, flat = wide - round, best = float.NegativeInfinity;
            for (int i = 0; i < 3; i++)
            {
                var d = q - c;
                float aside = d.Dot(a);
                var ray = d - a * aside;
                float far = ray.Length();
                ray = far > 1e-4f ? ray / far : a.Cross(Abs(a.Y) < .9f ? Vector3.Up : Vector3.Right).Normalized();
                float u = Abs(aside) - flat, v = far - core, gap = v;
                var toward = ray;
                if (u > 0 && v > 0)
                {
                    gap = Sqrt(u * u + v * v);
                    toward = (ray * v + a * (u * Sign(aside))) / gap;
                }
                else if (u > 0) (gap, toward) = (u, a * Sign(aside));
                float over = round + Radius - gap;
                if (over > best) (best, out_) = (over, toward);
                // The nearest point of the drum, and the point of the box nearest to that.
                var next = (c + a * Math.Clamp(aside, -flat, flat) + ray * Min(far, core)).Clamp(-Half, Half);
                if (next.DistanceSquaredTo(q) < 1e-7f) break;
                q = next;
            }
            normal = Turn * -out_;
            return best;
        }

        /// <summary>The same for another box, with the place where both meet.</summary>
        internal float Meet(in Block body, out Vector3 normal, out Vector3 point)
        {
            var c = (body.At - At) * Turn;
            var turn = Turn.Transposed() * body.Turn;
            Vector3 p = c, q = c.Clamp(-Half, Half);
            for (int i = 0; i < 6; i++)
            {
                p = c + turn * ((q - c) * turn).Clamp(-body.Half, body.Half);
                var next = p.Clamp(-Half, Half);
                if (next.DistanceSquaredTo(q) < 1e-7f) break;
                q = next;
            }
            var apart = p - q;
            float gap = apart.Length();
            if (gap > 1e-4f) apart /= gap;
            else
            {
                // Both cores overlap. Leave by the nearest face.
                var room = Half + turn.Column0.Abs() * body.Half.X + turn.Column1.Abs() * body.Half.Y + turn.Column2.Abs() * body.Half.Z - c.Abs();
                apart = room.X <= room.Y && room.X <= room.Z ? new(c.X >= 0 ? 1 : -1, 0, 0)
                    : room.Y <= room.Z ? new(0, c.Y >= 0 ? 1 : -1, 0) : new(0, 0, c.Z >= 0 ? 1 : -1);
                gap = -Min(room.X, Min(room.Y, room.Z));
            }
            normal = Turn * apart;
            point = At + Turn * q + normal * Radius;
            return Radius + body.Radius - gap;
        }

        /// <summary>How much of a straight way is free for a ball. Posts and rails are too thin
        /// to hide anything.</summary>
        internal float Sight(Vector3 from, Vector3 to, float radius)
        {
            const float thin = .35f;
            var half = Half;
            if (Max(Min(half.X, half.Y), Min(Max(half.X, half.Y), half.Z)) + Radius < thin) return 1;
            var way = (to - from) / 2;
            Vector3 p = (from + way - At) * Turn, d = way * Turn;
            float Gap(float t)
            {
                var q = p + d * t;
                return (q - q.Clamp(-half, half)).Length();
            }
            float limit = Min(Radius + radius, Gap(-1)) - .01f, blocked = Nearest(p, d, half, 1), clear = -1;
            if (Gap(blocked) >= limit) return 1;
            for (int k = 0; k < 12; k++)
            {
                float middle = (clear + blocked) / 2;
                if (Gap(middle) < limit) blocked = middle;
                else clear = middle;
            }
            return (clear + 1) / 2;
        }
    }

    /// <summary>Something that can be moved. Pose has its centre of mass and its axes, Build is
    /// its inertia about them and Wide its greatest width. Its solids follow each other from
    /// First on. Piece is its place in the list of what was laid out, and Key tells it from
    /// everything else on the island, whoever made that list. Wood is that of a tree, which
    /// stands until something breaks it. Right after each tree comes what is left of it then.</summary>
    internal readonly record struct Body(uint Key, int Piece, Transform3D Pose, float Mass, Vector3 Build, float Wide, int First, int Count, Timber.Wood? Wood);

    private const float Cell = 8;
    private readonly List<Block> _blocks = [];
    private readonly List<Body> _bodies = [];
    private Dictionary<(int, int), int[]> _squares = [];
    // The widest a machine reaches from its middle, which the squares allow for.
    internal const float Margin = 3;

    internal IReadOnlyList<Block> Blocks => _blocks;
    internal ReadOnlySpan<Body> Bodies => CollectionsMarshal.AsSpan(_bodies);

    internal void Add(in LandmarkModel.Solid solid, Transform3D pose) => _blocks.Add(Lay(solid, pose));

    internal static Block Lay(in LandmarkModel.Solid solid, Transform3D pose)
    {
        float scale = pose.Basis.Column0.Length();
        return new(pose * solid.At, (pose.Basis * solid.Turn).Orthonormalized(), solid.Half * scale, solid.Radius * scale);
    }

    internal void Add(in Block block) => _blocks.Add(block);

    /// <summary>A loose body with everything solid about it, in the place where it lies.</summary>
    internal void Add(uint key, int piece, Transform3D pose, float mass, Vector3 build, ReadOnlySpan<Block> blocks, Timber.Wood? wood = null)
    {
        float wide = 0;
        foreach (ref readonly var block in blocks)
        {
            _blocks.Add(block with { Loose = _bodies.Count });
            wide = Max(wide, 2 * (Max(block.Half.X, Max(block.Half.Y, block.Half.Z)) + block.Radius));
        }
        _bodies.Add(new(key, piece, pose, mass, build, wide, _blocks.Count - blocks.Length, blocks.Length, wood));
    }

    /// <summary>The tree that this was a part of, or else the body itself.</summary>
    internal int Root(int body) => Left(body) ? body - 1 : body;
    /// <summary>Whether this is only what is left of a tree.</summary>
    internal bool Left(int body) => _bodies[body] is { Wood: not null, Key: var key } && (key & 1) != 0;

    private Dictionary<uint, int>? _names;
    /// <summary>The body of a name. Only a ride with others asks for it.</summary>
    internal bool Find(uint key, out int body)
    {
        if (_names == null)
        {
            _names = new(_bodies.Count);
            for (int i = 0; i < _bodies.Count; i++) _names.TryAdd(_bodies[i].Key, i);
        }
        return _names.TryGetValue(key, out body);
    }

    /// <summary>Sort the solids into squares once all of them stand.</summary>
    internal void Settle()
    {
        var squares = new Dictionary<(int, int), List<int>>();
        for (int i = 0; i < _blocks.Count; i++)
        {
            var block = _blocks[i];
            if (block.Loose >= 0 && Left(block.Loose)) continue;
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

    /// <summary>List the solids that may be within so many metres, as many as there is room
    /// for. Gone has the bodies that no longer lie where they were laid.</summary>
    internal int Around(Vector3 at, float reach, ReadOnlySpan<bool> gone, Span<Block> found)
    {
        int count = 0;
        if (!_squares.TryGetValue((Square(at.X), Square(at.Z)), out var near)) return 0;
        foreach (int i in near)
        {
            ref readonly var block = ref CollectionsMarshal.AsSpan(_blocks)[i];
            float far = block.Reach + reach;
            if (at.DistanceSquaredTo(block.At) >= far * far || block.Loose >= 0 && gone[block.Loose]) continue;
            if (count == found.Length) break;
            found[count++] = block;
        }
        return count;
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
    /// of it. What it already touches may not come nearer.</summary>
    internal float Sight(Vector3 from, Vector3 to, float radius, ReadOnlySpan<bool> gone)
    {
        float free = 1;
        int steps = Steps(from, to, radius);
        for (int step = 0; step <= steps; step++)
        {
            var at = from.Lerp(to, (float)step / steps);
            if (!_squares.TryGetValue((Square(at.X), Square(at.Z)), out var near)) continue;
            foreach (int i in near)
            {
                ref readonly var block = ref CollectionsMarshal.AsSpan(_blocks)[i];
                if (block.Loose < 0 || !gone[block.Loose]) free = Min(free, block.Sight(from, to, radius));
            }
        }
        return free;
    }

    /// <summary>In how many steps a way misses no square that matters to it.</summary>
    internal static int Steps(Vector3 from, Vector3 to, float radius) => 1 + (int)(from.DistanceTo(to) / (Margin - radius));

    internal static int Square(float at) => (int)Floor(at / Cell);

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
