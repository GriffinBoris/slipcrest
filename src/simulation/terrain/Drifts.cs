using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>The sand around the ship in the dunes. A storm carries it into her lee: to
/// her left, to her right, or between her halves when it blows along her. So it lies in
/// one of three ways or somewhere between them, and which one follows from the clock and
/// the seed of the ride, like the storms. Every rider, replica and latecomer has the same.
/// tools/landmarks/tamarind.py shapes the three. base() in shaders/island.gdshaderinc
/// draws them.</summary>
internal static class Drifts
{
    private const double Step = .5;
    private static readonly byte[] Data = Godot.FileAccess.GetFileAsBytes("res://assets/landmarks/drifts.bin");
    private static readonly int Columns = BitConverter.ToInt32(Data, 0), Rows = BitConverter.ToInt32(Data, 4);
    private const int Head = 16;
    private static readonly World.Landmarks.Site Ship = Array.Find(World.Landmarks.Sites, site => site.Model == "tamarind");
    private static readonly double Cos = Math.Cos(Ship.Yaw), Sin = Math.Sin(Ship.Yaw);
    // The middle of the picture on the map.
    private static readonly double MiddleX = Ship.At.X + Cos * BitConverter.ToSingle(Data, 8) + Sin * BitConverter.ToSingle(Data, 12);
    private static readonly double MiddleZ = Ship.At.Y - Sin * BitConverter.ToSingle(Data, 8) + Cos * BitConverter.ToSingle(Data, 12);
    private static readonly double Reach = .5 * Step * Sqrt(Columns * Columns + Rows * Rows);

    /// <summary>What the sand adds to the survey, for the shares of the three ways.</summary>
    internal static double Height(double x, double z, Vector3 lie)
    {
        x -= MiddleX;
        z -= MiddleZ;
        if (!(Abs(x) < Reach && Abs(z) < Reach)) return 0;
        double u = (x * Cos - z * Sin) / Step + .5 * Columns, v = (x * Sin + z * Cos) / Step + .5 * Rows;
        if (!(u >= 1 && v >= 1 && u < Columns - 1 && v < Rows - 1)) return 0;
        int i = (int)u, j = (int)v;
        double f = u - i, g = v - j;
        // The same spline as the survey.
        double a = .5 * (1 - f) * (1 - f), c = .5 * f * f, b = 1 - a - c;
        double p = .5 * (1 - g) * (1 - g), r = .5 * g * g;
        int n = Head + 8 * (i - 1 + (j - 1) * Columns);
        double At(int k) => lie.X * Word(k) + lie.Y * Word(k + 2) + lie.Z * Word(k + 4);
        double Row(int k) => a * At(k) + b * At(k + 8) + c * At(k + 16);
        return p * Row(n) + (1 - p - r) * Row(n + 8 * Columns) + r * Row(n + 16 * Columns);
    }

    private static double Word(int at) => (Data[at] | Data[at + 1] << 8) / 4096.0 - 4;

    /// <summary>The shares of the three ways at a time of the ride. Each storm that reaches the
    /// ship shifts them while its gale blows, by a few centimetres a second at most, so the
    /// sand lifts or lowers whatever stands on it.</summary>
    internal static Vector3 Lie(double seconds, long seed, bool storms)
    {
        var lie = Vector3.Zero;
        float left = 1;
        for (int pass = storms ? StormFront.PassAt(seconds, seed) : 0; pass > 0 && left > .001f; pass--)
        {
            var storm = StormFront.Make(pass, seed);
            float moved = (float)storm.Carried(Ship.At, seconds);
            lie += left * moved * Laid(storm);
            left *= 1 - moved;
        }
        // The storm before the ride left the rest.
        return left > .001f ? lie + left * Laid(StormFront.Make(0, seed)) : lie / (1 - left);
    }

    private static Vector3 Laid(in StormFront storm)
    {
        double across = storm.Path.X * Cos - storm.Path.Z * Sin, aside = Smooth(.11, .25, Abs(across));
        return new(across > 0 ? (float)aside : 0, across > 0 ? 0 : (float)aside, (float)(1 - aside));
    }

    internal static Image Picture() => Image.CreateFromData(Columns, Rows, false, Image.Format.Rgba16, Data[Head..]);
    /// <summary>The middle of the picture, then the cosine and the sine of its turn.</summary>
    internal static Vector4 Place => new((float)MiddleX, (float)MiddleZ, (float)Cos, (float)Sin);
}
