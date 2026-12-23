namespace Slipcrest.Simulation;

internal static class MathEx
{
    public static double Smooth(double a, double b, double x)
    {
        double t = Math.Clamp((x - a) / (b - a), 0, 1);
        return t * t * (3 - 2 * t);
    }

    public static double Mix(double a, double b, double t) => a + (b - a) * t;
}
