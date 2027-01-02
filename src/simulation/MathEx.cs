namespace Slipcrest.Simulation;

internal static class MathEx
{
    public static double Smooth(double a, double b, double x)
    {
        double t = Math.Clamp((x - a) / (b - a), 0, 1);
        return t * t * (3 - 2 * t);
    }

    public static double Mix(double a, double b, double t) => a + (b - a) * t;

    /// <summary>A number from 0 to 1 for every whole place. shaders/surface.gdshaderinc has the
    /// same, and bed_noise there is the smooth one between them.</summary>
    public static float Grain(int x, int y)
    {
        uint n = ((uint)x * 2891336453u) ^ ((uint)y * 747796405u);
        n = ((n >> 16) ^ n) * 2246822519u;
        n = ((n >> 13) ^ n) * 3266489917u;
        return ((n >> 16) ^ n) * 2.3283064e-10f;
    }

    public static double Noise(double x, double y)
    {
        int i = (int)Math.Floor(x), j = (int)Math.Floor(y);
        double u = Smooth(0, 1, x - i), v = Smooth(0, 1, y - j);
        return Mix(Mix(Grain(i, j), Grain(i + 1, j), u), Mix(Grain(i, j + 1), Grain(i + 1, j + 1), u), v);
    }
}
