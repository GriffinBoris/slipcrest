using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

// Where rock stands up, its beds step out of the face as ledges. The survey only
// holds the smooth wall: a step finer than its two metres would break into pleats.
public partial class TerrainField
{
    /// <summary>What the ledges add to the height of a wall. Matches ledges() in
    /// shaders/relief.gdshaderinc.</summary>
    internal static double Ledges(double x, double z, double beds)
    {
        if (Island.Sheeted(x, z)) return 0;
        // Full on a broken wall, faint again where it is all but sheer.
        double slope = Island.Slope(x, z), steep = beds * Smooth(.8, 1.6, slope) * (1 - Smooth(2.2, 4.5, slope));
        if (steep < .002) return 0;
        double level = Island.Height(x, z) + 1.1 * Sin(.021 * x + .013 * z + 1.3 * Sin(.017 * z - .009 * x))
            + .22 * Sin(.37 * x + .29 * z + 1.7 * Sin(.21 * z - .16 * x));
        double great = Course(level, 6.1, 1);
        return steep * (great + .7 * Course(level + great, 1.7, 2));
    }

    // One bed after the other: a riser at its foot and a tread on top. Some are
    // harder than others and stand out further.
    private static double Course(double level, double size, uint kind)
    {
        double at = level / size, bed = Math.Floor(at), f = at - bed;
        uint n = unchecked((uint)(int)bed * 2891336453u ^ kind * 747796405u);
        n = unchecked((n >> 16 ^ n) * 2246822519u);
        double hard = .45 + .55 * ((n >> 16 ^ n) * (1.0 / uint.MaxValue));
        return .88 * size * hard * (Smooth(0, .42, f) - f);
    }

    /// <summary>A wall against the side of a machine. Anything lower than its
    /// middle, and any slope a tire can stand on, is ground.</summary>
    internal void Contact(ref World.SurfaceProbe probe)
    {
        const double pitch = .5, upright = 1.6 * pitch;
        const int most = 12;
        Vector3 p = probe.Center, reach = probe.Extent;
        double Bed(double x, double z) => Floor(x, z, p.Y);
        double limit = p.Y + .15, wide = reach.X + 1, deep = reach.Z + 1;
        if (Bed(p.X - wide, p.Z) < limit && Bed(p.X + wide, p.Z) < limit && Bed(p.X, p.Z - deep) < limit && Bed(p.X, p.Z + deep) < limit) return;
        int left = (int)Math.Floor((p.X - reach.X) / pitch), top = (int)Math.Floor((p.Z - reach.Z) / pitch);
        int columns = Min(most, (int)Ceiling((p.X + reach.X) / pitch) - left + 1), rows = Min(most, (int)Ceiling((p.Z + reach.Z) / pitch) - top + 1);
        Span<Vector3> corner = stackalloc Vector3[most * most];
        for (int j = 0; j < rows; j++)
            for (int i = 0; i < columns; i++)
            {
                double x = (left + i) * pitch, z = (top + j) * pitch;
                corner[j * most + i] = new((float)x, (float)(Bed(x, z) + Lift(x, z)), (float)z);
            }
        for (int j = 0; j < rows - 1; j++)
            for (int i = 0; i < columns - 1; i++)
            {
                int n = j * most + i;
                Vector3 nw = corner[n], ne = corner[n + 1], sw = corner[n + most], se = corner[n + most + 1];
                float high = Max(Max(nw.Y, ne.Y), Max(sw.Y, se.Y)), low = Min(Min(nw.Y, ne.Y), Min(sw.Y, se.Y));
                if (high - low < upright || high < limit) continue;
                probe.Face(nw, sw, ne);
                probe.Face(ne, sw, se);
            }
    }
}
