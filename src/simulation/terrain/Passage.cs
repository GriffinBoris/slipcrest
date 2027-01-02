using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>Ground below ground: tunnels that a machine can ride through. Each bore
/// follows stations along a curve. Whether a point belongs to the hill above or to
/// the bore below follows from its height alone, so nothing is stored and every
/// replica agrees. Heights come from the hill at both mouths when it loads.</summary>
internal sealed class Passage
{
    /// <summary>One cross-section: where it is, how far its floor lies above the line
    /// between both ends, half its width, its height, and the share of that height
    /// that is an arch. Without any height it is a deck in the open air.</summary>
    internal readonly record struct Station(double X, double Z, double Rise, double Half, double High, double Arch);

    /// <summary>How the floor of a bore ends: on the hill, level with its other end, on
    /// the floor of an earlier bore, or at the height of the anchor.</summary>
    internal enum End : byte { Hill, Level, Joined, Fixed }

    /// <summary>Relief is what lies on the floor in metres, Along rows between two
    /// stations and Across columns from the left wall to the right.</summary>
    internal sealed record Plan(string Name, Station[] Line, End First, End Last, float[] Relief);

    /// <summary>Where the hill is cut away: a box in plan with round corners. Turn is
    /// its long axis. The portal covers the edge. A lid is a flat roof this far above
    /// the floor, where a concrete room stands out of the slope.</summary>
    internal readonly record struct Hole(double X, double Z, double TurnX, double TurnZ, double Long, double Wide, double Round, double Lid)
    {
        /// <summary>The distance to the edge, negative inside. Match hole() in the ground shader.</summary>
        internal double Edge(double x, double z)
        {
            double dx = x - X, dz = z - Z;
            double u = Abs(dx * TurnX + dz * TurnZ) - Long + Round, v = Abs(dz * TurnX - dx * TurnZ) - Wide + Round;
            double a = Max(u, 0), b = Max(v, 0);
            return Sqrt(a * a + b * b) + Min(Max(u, v), 0) - Round;
        }
    }

    internal const int Along = 4, Across = 24;
    private const double Cell = 8;
    // How far behind a wall a body is still pushed back into the bore.
    private const double Behind = 1.2;

    private sealed class Bore
    {
        internal Station[] Line = [];
        // The planes between segments lie halfway between both headings, so a point
        // that crosses one keeps its place across the bore.
        internal (double X, double Z)[] Plane = [], Heading = [];
        internal double[] Way = [];
        internal float[] Floor = [], Relief = [];
        // Which segments pass through each square of the plan.
        internal double Left, Top;
        internal int Wide, Deep;
        internal int[] First = [], Segments = [];
    }

    /// <summary>A place in a bore: its segment, the share along it and the metres to
    /// the right of its line.</summary>
    private readonly record struct Spot(Bore Bore, int Segment, double T, double Side, double Half, double High, double Arch);

    private readonly Bore[] _bores;
    internal readonly Hole[] Holes;
    /// <summary>Where bores open on the hill. Riders need the ground before them.</summary>
    internal readonly Vector2[] Mouths;
    internal readonly Rect2 Bounds;

    internal Passage(Plan[] plans, Hole[] holes, Func<double, double, double> hill, double anchor = 0)
    {
        Holes = holes;
        Mouths = [.. plans.SelectMany(plan => ((End, Station)[])[(plan.First, plan.Line[0]), (plan.Last, plan.Line[^1])])
            .Where(end => end.Item1 == End.Hill).Select(end => new Vector2((float)end.Item2.X, (float)end.Item2.Z))];
        _bores = new Bore[plans.Length];
        double left = 1e9, top = 1e9, right = -1e9, low = -1e9;
        for (int i = 0; i < plans.Length; i++)
        {
            var bore = _bores[i] = Lay(plans[i]);
            Level(bore, plans[i], hill, i, anchor);
            (left, top) = (Min(left, bore.Left), Min(top, bore.Top));
            (right, low) = (Max(right, bore.Left + bore.Wide * Cell), Max(low, bore.Top + bore.Deep * Cell));
        }
        Bounds = new((float)left, (float)top, (float)(right - left), (float)(low - top));
    }

    private static Bore Lay(Plan plan)
    {
        var line = plan.Line;
        int n = line.Length;
        var bore = new Bore { Line = line, Heading = new (double, double)[n - 1], Plane = new (double, double)[n], Way = new double[n] };
        for (int i = 0; i < n - 1; i++)
        {
            double x = line[i + 1].X - line[i].X, z = line[i + 1].Z - line[i].Z, long_ = Sqrt(x * x + z * z);
            bore.Heading[i] = (x / long_, z / long_);
            bore.Way[i + 1] = bore.Way[i] + long_;
        }
        for (int i = 0; i < n; i++)
        {
            var (a, b) = (bore.Heading[Max(0, i - 1)], bore.Heading[Min(n - 2, i)]);
            double x = a.X + b.X, z = a.Z + b.Z, size = Sqrt(x * x + z * z);
            bore.Plane[i] = (x / size, z / size);
        }
        double wide = line.Max(at => at.Half) + Behind + 1;
        bore.Left = line.Min(at => at.X) - wide;
        bore.Top = line.Min(at => at.Z) - wide;
        bore.Wide = (int)((line.Max(at => at.X) + wide - bore.Left) / Cell) + 1;
        bore.Deep = (int)((line.Max(at => at.Z) + wide - bore.Top) / Cell) + 1;
        var squares = new List<int>[bore.Wide * bore.Deep];
        for (int i = 0; i < squares.Length; i++) squares[i] = [];
        for (int i = 0; i < n - 1; i++)
        {
            int Column(double x) => (int)((x - bore.Left) / Cell);
            int Row(double z) => (int)((z - bore.Top) / Cell);
            for (int z = Row(Min(line[i].Z, line[i + 1].Z) - wide + .5); z <= Row(Max(line[i].Z, line[i + 1].Z) + wide - .5); z++)
                for (int x = Column(Min(line[i].X, line[i + 1].X) - wide + .5); x <= Column(Max(line[i].X, line[i + 1].X) + wide - .5); x++)
                    squares[x + z * bore.Wide].Add(i);
        }
        bore.First = new int[squares.Length + 1];
        for (int i = 0; i < squares.Length; i++) bore.First[i + 1] = bore.First[i] + squares[i].Count;
        bore.Segments = [.. squares.SelectMany(square => square)];
        return bore;
    }

    // Raise the floor between its ends and lay the relief on it. Near a mouth it
    // takes the shape of the hill outside.
    private void Level(Bore bore, Plan plan, Func<double, double, double> hill, int earlier, double anchor)
    {
        var line = bore.Line;
        int n = line.Length, rows = (n - 1) * Along + 1;
        double Height(Station at, End end)
        {
            if (end == End.Hill) return hill(at.X, at.Z);
            if (end == End.Fixed) return anchor;
            var spot = Nearest(at.X, at.Z, earlier);
            return Sole(spot);
        }
        double first = plan.First == End.Level ? Height(line[^1], plan.Last) : Height(line[0], plan.First);
        double last = plan.Last == End.Level ? first : Height(line[^1], plan.Last);
        double whole = bore.Way[^1];
        double Profile(int i) => Mix(first, last, bore.Way[i] / whole) + line[i].Rise;
        // The slope at each station for a curve without kinks.
        var grade = new double[n];
        for (int i = 0; i < n; i++)
        {
            int a = Max(0, i - 1), b = Min(n - 1, i + 1);
            grade[i] = (Profile(b) - Profile(a)) / (bore.Way[b] - bore.Way[a]);
        }
        bore.Relief = plan.Relief;
        bore.Floor = new float[rows * (Across + 1)];
        for (int row = 0; row < rows; row++)
        {
            int i = Min(row / Along, n - 2);
            double t = (double)row / Along - i, long_ = bore.Way[i + 1] - bore.Way[i], s = 1 - t;
            double y = Profile(i) * s * s * (1 + 2 * t) + Profile(i + 1) * t * t * (3 - 2 * t)
                + long_ * (grade[i] * t * s * s - grade[i + 1] * t * t * s);
            double way = bore.Way[i] + t * long_, half = Mix(line[i].Half, line[i + 1].Half, t);
            for (int k = 0; k <= Across; k++)
            {
                double side = half * (2.0 * k / Across - 1);
                var (x, z) = Point(bore, i, t, side);
                double height = y + plan.Relief[row * (Across + 1) + k];
                height = Meet(height, plan.First, way);
                height = Meet(height, plan.Last, whole - way);
                bore.Floor[row * (Across + 1) + k] = (float)height;

                double Meet(double own, End end, double inside)
                {
                    if (end == End.Hill) return Mix(hill(x, z), own, Smooth(0, 9, inside));
                    if (end != End.Joined) return own;
                    // Inside the other bore both floors are one.
                    var spot = Nearest(x, z, earlier, out double away);
                    return Mix(Sole(spot), own, Smooth(0, 5, away));
                }
            }
        }
    }

    // The point some metres to the right of the line.
    private static (double X, double Z) Point(Bore bore, int i, double t, double side)
    {
        var (a, b) = (bore.Line[i], bore.Line[i + 1]);
        var (x, z) = bore.Heading[i];
        (double, double) Corner(Station at, (double X, double Z) plane)
        {
            // Along the plane, this far from the heading's own line.
            double reach = side / (plane.X * x + plane.Z * z);
            return (at.X - plane.Z * reach, at.Z + plane.X * reach);
        }
        var (ax, az) = Corner(a, bore.Plane[i]);
        var (bx, bz) = Corner(b, bore.Plane[i + 1]);
        return (Mix(ax, bx, t), Mix(az, bz, t));
    }

    private static Spot In(Bore bore, int i, double x, double z)
    {
        var (a, b) = (bore.Line[i], bore.Line[i + 1]);
        double from = (x - a.X) * bore.Plane[i].X + (z - a.Z) * bore.Plane[i].Z;
        double to = (b.X - x) * bore.Plane[i + 1].X + (b.Z - z) * bore.Plane[i + 1].Z;
        double t = from + to > 1e-9 ? from / (from + to) : .5;
        double side = (z - a.Z) * bore.Heading[i].X - (x - a.X) * bore.Heading[i].Z;
        return new(bore, i, from < 0 ? Min(t, -1e-9) : to < 0 ? Max(t, 1 + 1e-9) : t, side,
            Mix(a.Half, b.Half, Clamp(t, 0, 1)), Mix(a.High, b.High, Clamp(t, 0, 1)), Mix(a.Arch, b.Arch, Clamp(t, 0, 1)));
    }

    // The bore that holds a point deepest, or none within the margin.
    private bool Find(double x, double z, double margin, out Spot spot)
    {
        spot = default;
        double best = -margin;
        bool found = false;
        foreach (var bore in _bores)
        {
            double u = (x - bore.Left) / Cell, v = (z - bore.Top) / Cell;
            if (u < 0 || v < 0 || u >= bore.Wide || v >= bore.Deep) continue;
            int square = (int)u + (int)v * bore.Wide;
            for (int k = bore.First[square]; k < bore.First[square + 1]; k++)
            {
                var here = In(bore, bore.Segments[k], x, z);
                if (here.T < 0 || here.T > 1) continue;
                double room = here.Half - Abs(here.Side);
                if (room < best) continue;
                (best, spot, found) = (room, here, true);
            }
        }
        return found;
    }

    // The closest place in the first so many bores, for building. The planes between
    // segments cross far off a bend, so the plain distance to each segment decides.
    private Spot Nearest(double x, double z, int count) => Nearest(x, z, count, out _);

    private Spot Nearest(double x, double z, int count, out double away)
    {
        Spot best = default;
        away = double.PositiveInfinity;
        for (int b = 0; b < count; b++)
            for (int i = 0; i < _bores[b].Line.Length - 1; i++)
            {
                var (from, to) = (_bores[b].Line[i], _bores[b].Line[i + 1]);
                double dx = to.X - from.X, dz = to.Z - from.Z;
                double t = Clamp(((x - from.X) * dx + (z - from.Z) * dz) / (dx * dx + dz * dz), 0, 1);
                double px = x - from.X - t * dx, pz = z - from.Z - t * dz, far = Sqrt(px * px + pz * pz) - Mix(from.Half, to.Half, t);
                if (far >= away) continue;
                away = far;
                var here = In(_bores[b], i, x, z);
                best = here with { T = far > 0 ? t : Clamp(here.T, 0, 1), Side = Clamp(here.Side, -here.Half, here.Half) };
            }
        return best;
    }

    private static double Sole(in Spot spot) => Sample(spot.Bore.Floor, spot);

    private static double Sample(float[] floor, in Spot spot)
    {
        double u = (spot.Segment + spot.T) * Along, v = (Clamp(spot.Side / spot.Half, -1, 1) + 1) * .5 * Across;
        int i = Min((int)u, (spot.Bore.Line.Length - 1) * Along - 1), k = Min((int)v, Across - 1), at = i * (Across + 1) + k;
        double f = u - i, g = v - k;
        return Mix(Mix(floor[at], floor[at + 1], g), Mix(floor[at + Across + 1], floor[at + Across + 2], g), f);
    }

    /// <summary>The floor under a point in plan, and the height that is free above it.</summary>
    internal bool Floor(double x, double z, out double floor, out double high)
    {
        (floor, high) = (0, 0);
        if (!Find(x, z, 0, out var spot)) return false;
        (floor, high) = (Sole(spot), spot.High);
        return true;
    }

    /// <summary>Whether a deck spans this place.</summary>
    internal bool Deck(double x, double z) => Find(x, z, Behind, out var spot) && spot.High <= 0;

    /// <summary>The floor with its relief, carried on level under the walls.</summary>
    internal double Bed(double x, double z)
    {
        if (!Find(x, z, Behind, out var spot)) spot = Nearest(x, z, _bores.Length);
        return Sole(spot);
    }

    /// <summary>The height that a model of the lining counts from. It carries the
    /// relief itself.</summary>
    internal double Foot(double x, double z)
    {
        if (!Find(x, z, Behind, out var spot)) spot = Nearest(x, z, _bores.Length);
        return Sole(spot) - Sample(spot.Bore.Relief, spot);
    }

    /// <summary>Is the hill cut away here? A lid closes the room below again.</summary>
    internal bool Open(double x, double z, out double lid)
    {
        lid = 0;
        foreach (ref readonly var hole in Holes.AsSpan())
        {
            if (hole.Edge(x, z) >= 0) continue;
            lid = hole.Lid;
            return true;
        }
        return false;
    }

    /// <summary>Whether rock or a lid lies over the floor here. A deck and a cutting have the sky.</summary>
    internal bool Roofed(double x, double z) =>
        Find(x, z, Behind, out var spot) && spot.High > 0 && (!Open(x, z, out double lid) || lid > 0);

    /// <summary>The ground for something at this height: the floor of a bore, or the
    /// hill. Anything below the middle of the rock between them is in the bore.</summary>
    internal double Ground(double x, double y, double z, double hill) =>
        Below(x, y, z, hill, out double floor, out double over) ? floor : over;

    /// <summary>Whether a point is in a bore, with its floor and the ground above it.
    /// The floor runs on a little under the walls, so what stands beside one does not
    /// meet the top of the hill there.</summary>
    internal bool Below(double x, double y, double z, double hill, out double floor, out double over)
    {
        (floor, over) = (0, hill);
        if (!Find(x, z, Behind, out var spot)) return false;
        bool beside = Abs(spot.Side) > spot.Half;
        double high = spot.High;
        // A deck carries what is on it. Lower down one passes beneath.
        if (high <= 0 && beside) return false;
        floor = Sole(spot);
        // Where the sand lies over its planks, the sand does.
        if (high <= 0) return hill <= floor && (hill > floor - .35 || y > floor - .1);
        if (Open(x, z, out double lid))
        {
            if (lid > 0) over = floor + lid;
            else if (!beside) return true;
        }
        // The hill is still whole in front of a mouth and carries a machine there.
        else if (!beside && over < floor + high) return false;
        return over < floor + high ? y < over - .25 : y < (floor + high + over) * .5;
    }

    /// <summary>The normal of the floor, from slopes over a quarter of a metre.</summary>
    internal Vector3 Normal(double x, double z)
    {
        const double d = .25;
        if (!Floor(x, z, out double here, out _)) return Vector3.Up;
        double At(double px, double pz) => Floor(px, pz, out double y, out _) ? y : double.NaN;
        // Beside a wall only one side has a floor.
        double Slope(double less, double more) =>
            double.IsNaN(less) ? double.IsNaN(more) ? 0 : (more - here) / d : double.IsNaN(more) ? (here - less) / d : (more - less) / (2 * d);
        double x_ = Slope(At(x - d, z), At(x + d, z)), z_ = Slope(At(x, z - d), At(x, z + d));
        return new Vector3((float)-x_, 1, (float)-z_).Normalized();
    }

    /// <summary>The room between a point in a bore and its nearest wall or roof, and
    /// the way back from it. Where bores meet the wider room counts.</summary>
    internal double Room(Vector3 p, out Vector3 away)
    {
        away = default;
        double best = double.NegativeInfinity;
        foreach (var bore in _bores)
        {
            double u = (p.X - bore.Left) / Cell, v = (p.Z - bore.Top) / Cell;
            if (u < 0 || v < 0 || u >= bore.Wide || v >= bore.Deep) continue;
            int square = (int)u + (int)v * bore.Wide;
            for (int k = bore.First[square]; k < bore.First[square + 1]; k++)
            {
                var here = In(bore, bore.Segments[k], p.X, p.Z);
                if (here.T < 0 || here.T > 1 || here.High <= 0 || here.Half - Abs(here.Side) < -Behind) continue;
                double room = Section(here, p.Y - Sole(here), out double side, out double down);
                if (room <= best) continue;
                best = room;
                var (x, z) = bore.Heading[here.Segment];
                away = new((float)(-z * side), (float)-down, (float)(x * side));
            }
        }
        return best;
    }

    // Upright walls carry a flat roof or half an ellipse. Side and down lead back in.
    private static double Section(in Spot spot, double v, out double side, out double down)
    {
        double wall = spot.Half - Abs(spot.Side), roof = spot.High - v, rise = spot.Arch * spot.High, spring = spot.High - rise;
        (side, down) = (spot.Side > 0 ? -1 : 1, 0);
        if (rise < .01 || v <= spring)
        {
            if (rise >= .01 || wall <= roof) return wall;
            (side, down) = (0, 1);
            return roof;
        }
        double a = spot.Side / spot.Half, b = (v - spring) / rise, k = Sqrt(a * a + b * b);
        if (k < .2) return Min(spot.Half, rise) * (1 - k);
        double gx = a / spot.Half, gy = b / rise, steep = Sqrt(gx * gx + gy * gy);
        (side, down) = (-gx / steep, gy / steep);
        return (1 - k) * k / steep;
    }

    /// <summary>Walls and roof against a capsule. The bore is hollow, so the ends of
    /// the capsule meet it first, and points between them where two bores meet.</summary>
    internal void Contact(Vector3 center, Vector3 axis, float radius, float reach, double hill, ref Vector4 hit, ref float lever)
    {
        if (!Bounds.HasPoint(new(center.X, center.Z)) || !Below(center.X, center.Y, center.Z, hill, out _, out _)) return;
        // In a cutting there is nothing above the edge of the hill.
        bool open = Open(center.X, center.Z, out double lid) && lid <= 0;
        for (int k = -2; k <= 2; k++)
        {
            float t = reach * k / 2;
            var p = center + axis * t;
            if (open && p.Y > hill) continue;
            double room = Room(p, out var away);
            if (double.IsInfinity(room) || radius - room <= hit.W) continue;
            hit = new(away.X, away.Y, away.Z, (float)(radius - room));
            lever = t;
        }
    }

    /// <summary>How far a camera may stand from what it looks at, as a share of the
    /// way, so that it stays in the same bore.</summary>
    internal float Sight(Vector3 from, Vector3 to, float margin, double hill)
    {
        if (!Bounds.HasPoint(new(from.X, from.Z)) || !Below(from.X, from.Y, from.Z, hill, out _, out _)) return 1;
        const int steps = 24;
        for (int i = 1; i <= steps; i++)
        {
            var p = from.Lerp(to, (float)i / steps);
            if (Free(p, margin)) continue;
            // A mouth leads out into the open.
            if (!Find(p.X, p.Z, Behind, out _)) return 1;
            float free = (i - 1f) / steps, step = .5f / steps;
            for (int k = 0; k < 6; k++, step *= .5f)
                if (Free(from.Lerp(to, free + step), margin)) free += step;
            return free;
        }
        return 1;
    }

    // Nothing stands around a deck.
    private bool Free(Vector3 p, float margin) => Open(p.X, p.Z, out double lid) && lid <= 0 || Room(p, out _) >= margin
        || Find(p.X, p.Z, Behind, out var spot) && spot.High <= 0;
}
