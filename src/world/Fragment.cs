using Godot;
using static System.MathF;

namespace Slipcrest.World;

/// <summary>A body of its own within a natural piece: the block itself, a splinter that broke
/// off it or one branch of a tangle. Middle is its centre of mass, Turn its axes and Build
/// its inertia about them for one kilogram in a cubic metre, all at the size of the model.</summary>
internal sealed record Fragment(LandmarkModel.Part Part, LandmarkModel.Solid[] Solids, Vector3 Middle, Basis Turn, float Volume, Vector3 Build)
{
    // A shader finds the number of a fragment above the kind of stone it is made of.
    private const int Kinds = 32;

    /// <summary>Take a part to pieces. What grew as one stays together.</summary>
    internal static Fragment[] Split(LandmarkModel model, LandmarkModel.Part part, bool whole)
    {
        var points = part.Points;
        var root = Enumerable.Range(0, points.Length).ToArray();
        int Root(int i)
        {
            while (root[i] != i) i = root[i] = root[root[i]];
            return i;
        }
        void Join(int a, int b)
        {
            (a, b) = (Root(a), Root(b));
            root[Math.Max(a, b)] = Math.Min(a, b);
        }
        // A corner with several normals is several points in one place.
        var places = new Dictionary<Vector3, int>();
        for (int i = 0; i < points.Length; i++)
            if (!places.TryAdd(points[i], i) || whole) Join(i, whole ? 0 : places[points[i]]);
        for (int i = 0; i < part.Corners.Length; i++) Join(part.Corners[i], part.Corners[i / 3 * 3]);
        // Simplified forms have points of their own. Each goes with the nearest of the others.
        var drawn = part.Corners.Distinct().ToArray();
        foreach (int i in Enumerable.Range(0, points.Length).Except(drawn)) Join(i, drawn.MinBy(k => points[k].DistanceSquaredTo(points[i])));
        var groups = Enumerable.Range(0, points.Length).GroupBy(Root).Select(group => group.ToArray()).ToArray();
        var centres = Array.ConvertAll(groups, mine => Centre(mine.Select(i => points[i])));
        var solids = model.Solids.Where(solid => solid.Part == part.Name).ToLookup(solid =>
            Enumerable.Range(0, groups.Length).MinBy(k => centres[k].DistanceSquaredTo(solid.At)));
        return [.. groups.Select((mine, k) => Weigh(Take(part, mine, k), [.. solids[k]]))];
    }

    /// <summary>The whole part, each point of which knows its fragment.</summary>
    internal static LandmarkModel.Part Mark(LandmarkModel.Part part, Fragment[] fragments)
    {
        var wear = (Vector2[])part.Wear.Clone();
        var owner = new Dictionary<Vector3, int>();
        for (int k = 0; k < fragments.Length; k++)
            foreach (var p in fragments[k].Part.Points) owner[p] = k;
        for (int i = 0; i < wear.Length; i++) wear[i].X += Kinds * owner[part.Points[i]];
        return part with { Wear = wear };
    }

    private static Vector3 Centre(IEnumerable<Vector3> points)
    {
        Vector3 low = Vector3.Inf, high = -Vector3.Inf;
        foreach (var p in points) (low, high) = (low.Min(p), high.Max(p));
        return (low + high) / 2;
    }

    private static LandmarkModel.Part Take(LandmarkModel.Part part, int[] mine, int number)
    {
        var renamed = new int[part.Points.Length];
        Array.Fill(renamed, -1);
        for (int i = 0; i < mine.Length; i++) renamed[mine[i]] = i;
        T[] Pick<T>(T[] from) => Array.ConvertAll(mine, i => from[i]);
        int[] Corners(int[] from) => [.. from.Select(i => renamed[i]).Where(i => i >= 0)];
        return part with
        {
            Name = $"{part.Name}.{number}", Points = Pick(part.Points), Normals = Pick(part.Normals), Metres = Pick(part.Metres), Wear = Pick(part.Wear), Shade = Pick(part.Shade),
            Corners = Corners(part.Corners), Levels = [.. part.Levels.Select(level => (level.Size, Corners(level.Corners))).Where(level => level.Item2.Length > 0)]
        };
    }

    // Mass and inertia are those of the drawn shape, as a sum of pyramids over its triangles.
    private static Fragment Weigh(LandmarkModel.Part part, LandmarkModel.Solid[] solids)
    {
        var origin = Centre(part.Points);
        var middle = Vector3.Zero;
        float volume = 0;
        Basis spread = new(Vector3.Zero, Vector3.Zero, Vector3.Zero);
        for (int i = 0; i < part.Corners.Length; i += 3)
        {
            Vector3 a = part.Points[part.Corners[i]] - origin, b = part.Points[part.Corners[i + 1]] - origin, c = part.Points[part.Corners[i + 2]] - origin, d = a + b + c;
            float share = a.Dot(b.Cross(c)) / 6;
            volume += share;
            middle += d * (share / 4);
            // The mean of every product of two coordinates within a pyramid.
            foreach (var p in (ReadOnlySpan<Vector3>)[a, b, c, d])
                for (int k = 0; k < 3; k++) spread[k] += p * (p[k] * share / 20);
        }
        middle /= volume;
        for (int k = 0; k < 3; k++) spread[k] = spread[k] / volume - middle * middle[k];
        var turn = Axes(ref spread);
        volume = Abs(volume);
        var wide = new Vector3(spread[0][0], spread[1][1], spread[2][2]);
        middle += origin;
        return new(part, solids.Length > 0 ? solids : [Fit(part, middle, turn, volume)], middle, turn, volume,
            new Vector3(wide.Y + wide.Z, wide.Z + wide.X, wide.X + wide.Y) * volume);
    }

    // The principal axes of a symmetric matrix after Jacobi, which is left with them as its diagonal.
    private static Basis Axes(ref Basis matrix)
    {
        var turn = Basis.Identity;
        for (int round = 0; round < 24; round++)
        {
            int p = round % 3, q = (p + 1) % 3;
            float off = matrix[p][q];
            if (Abs(off) < 1e-9f) continue;
            float half = (matrix[q][q] - matrix[p][p]) / (2 * off), t = (half < 0 ? -1 : 1) / (Abs(half) + Sqrt(half * half + 1));
            float c = 1 / Sqrt(t * t + 1), s = t * c;
            var spin = Basis.Identity;
            spin[p, p] = spin[q, q] = c;
            spin[q, p] = s;
            spin[p, q] = -s;
            matrix = spin.Transposed() * matrix * spin;
            turn *= spin;
        }
        return turn;
    }

    // A rounded box that fills most of a splinter, or a rod as thick as a bent stick.
    private static LandmarkModel.Solid Fit(LandmarkModel.Part part, Vector3 middle, Basis turn, float volume)
    {
        Vector3 low = Vector3.Inf, high = -Vector3.Inf;
        foreach (var point in part.Points)
        {
            var p = (point - middle) * turn;
            (low, high) = (low.Min(p), high.Max(p));
        }
        Vector3 half = (high - low) * .45f, at = middle + turn * ((low + high) / 2);
        int along = (int)half.MaxAxisIndex();
        float thick = Sqrt(volume / (Mathf.Pi * 2 * half[along]));
        if (half[along] > 4 * thick)
        {
            var line = Vector3.Zero;
            line[along] = half[along] - thick;
            return new(part.Name, part.Seat, at, turn, line, thick);
        }
        float round = .55f * half[(int)half.MinAxisIndex()];
        return new(part.Name, part.Seat, at, turn, half - Vector3.One * round, round);
    }
}
