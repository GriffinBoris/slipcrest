using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;

namespace Slipcrest.Tests;

/// <summary>Compare a complete submerged transport step against an
/// independent double precision midpoint integration at 30,720 Hz.</summary>
public partial class SedimentFixture : RefCounted
{
    public string Check()
    {
        const double dt = 1.0 / 30, h = dt / 1024, gravity = 9.81 * 1.65 / 2.65;
        using var pool = new Slipcrest.Runtime.FordPatch { Depth = 30 };
        double maxGap = 0, maxSpeed = 0;
        int trials = 0;
        foreach (double speed in new[] { 0, .15, .35, .8, 1, 2, 6, 9, 14, 18, 25 })
            for (int degrees = -90; degrees <= 90; degrees += 5)
                for (int mm = 2; mm <= 8; mm++)
                {
                    double theta = degrees * PI / 180, d = mm * .001;
                    double terminal = 1.65 * 9.81 * d * d /
                        (18e-6 + Sqrt(.75 * 1.65 * 9.81 * d * d * d));
                    double drag = gravity / (terminal * terminal);
                    double u = speed * Cos(theta), v = speed * Sin(theta);
                    var state = new Motion { Position = new(0, 7, 0), Velocity = new((float)u, (float)v, 0) };
                    var load = new Load { Fineness = (8 - mm) / 6.0 };
                    var next = load.Predict(state, dt, Vector3.Right * 12, pool.soil, out var delta, out bool underwater);
                    var final = delta + state.Velocity;
                    if (!underwater || !next.IsFinite() || !final.IsFinite()) return "unstable submerged prediction";
                    double x = 0, y = 7;
                    for (int i = 0; i < 1024; ++i)
                    {
                        double rate = drag * Sqrt(u * u + v * v);
                        double a = u - .5 * h * rate * u;
                        double b = v - .5 * h * (gravity + rate * v);
                        rate = drag * Sqrt(a * a + b * b);
                        x += h * a;
                        y += h * b;
                        u -= h * rate * a;
                        v -= h * (gravity + rate * b);
                    }
                    double gap = Sqrt(Pow(x - next.X, 2) + Pow(y - next.Y, 2));
                    double error = Sqrt(Pow(u - final.X, 2) + Pow(v - final.Y, 2));
                    maxGap = Max(maxGap, gap);
                    maxSpeed = Max(maxSpeed, error);
                    if (gap > .00035 || error > .0055)
                        return $"drag error at {mm} mm, {speed} m/s, {degrees} deg, {gap} m, {error} m/s";
                    ++trials;
                }
        GD.Print($"  {trials} underwater trajectories, max error {1000 * maxGap:0.000} mm, {maxSpeed:0.00000} m/s");
        return "";
    }
}
