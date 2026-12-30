using Godot;
using System.Runtime.InteropServices;
using static System.Math;

namespace Slipcrest.Simulation.Terrain;

// Where the wheels run on a worn track. Wear alone is a soft band four metres
// coarse. The signed distance to the middle of the track can be read between the
// same samples without losing its shape, so two ruts stay sharp in it.
internal static partial class Island
{
    // Tenths of a metre to the nearest track, negative on its left.
    private static readonly sbyte[] Lines = Follow();

    private static sbyte[] Follow()
    {
        const double reach = 12.6;
        var line = new sbyte[Coarse * Coarse];
        Array.Fill(line, sbyte.MaxValue);
        var bytes = Godot.FileAccess.GetFileAsBytes("res://assets/island/tracks.bin").AsSpan();
        var counts = MemoryMarshal.Cast<byte, int>(bytes);
        var points = MemoryMarshal.Cast<byte, Vector3>(bytes[(4 * (1 + counts[0]))..]);
        for (int track = 1, at = 0; track <= counts[0]; at += counts[track++])
            for (int i = at; i < at + counts[track] - 1; i++)
            {
                double ax = points[i].X, az = points[i].Y, dx = points[i + 1].X - ax, dz = points[i + 1].Y - az;
                double square = dx * dx + dz * dz;
                if (square < 1e-6) continue;
                int left = Max(0, (int)((Min(ax, ax + dx) - reach + Half) / 4)), right = Min(Coarse - 1, (int)((Max(ax, ax + dx) + reach + Half) / 4) + 1);
                int top = Max(0, (int)((Min(az, az + dz) - reach + Half) / 4)), low = Min(Coarse - 1, (int)((Max(az, az + dz) + reach + Half) / 4) + 1);
                for (int row = top; row <= low; row++)
                    for (int column = left; column <= right; column++)
                    {
                        double x = 4 * column - Half - ax, z = 4 * row - Half - az, t = Clamp((x * dx + z * dz) / square, 0, 1);
                        double u = x - t * dx, v = z - t * dz, away = Sqrt(u * u + v * v);
                        ref sbyte held = ref line[row * Coarse + column];
                        if (away >= reach || 10 * away >= Abs(held)) continue;
                        held = (sbyte)(dx * z - dz * x < 0 ? -10 * away : 10 * away);
                    }
            }
        return line;
    }

    /// <summary>Metres to the middle of the nearest track, at most 12.7. Matches
    /// track_line() in shaders/island.gdshaderinc.</summary>
    internal static double Line(double x, double z)
    {
        double u = Clamp((x + Half) * .25, 0, Coarse - 1.000001), v = Clamp((z + Half) * .25, 0, Coarse - 1.000001);
        int n = (int)u + (int)v * Coarse;
        double a = Lines[n], b = Lines[n + 1], c = Lines[n + Coarse], d = Lines[n + Coarse + 1];
        double near = Abs(a);
        double anchor = a;
        if (Abs(b) < near) (near, anchor) = (Abs(b), b);
        if (Abs(c) < near) (near, anchor) = (Abs(c), c);
        if (Abs(d) < near) (near, anchor) = (Abs(d), d);
        // Two samples on opposite sides of one line are no further from it together
        // than they are apart. Otherwise they belong to two tracks of a junction.
        double Same(double s) => s * anchor < 0 && Abs(s) + near > 60 ? -s : s;
        (a, b, c, d) = (Same(a), Same(b), Same(c), Same(d));
        double f = u - (int)u, g = v - (int)v;
        return .1 * Abs((a + (b - a) * f) * (1 - g) + (c + (d - c) * f) * g);
    }
}
