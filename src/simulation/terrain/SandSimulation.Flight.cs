using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

public partial class SandSimulation
{
    // Endpoints can both be clear when the trajectory crosses a narrow bank.
    private double Crossing(Vector3 p, Vector3 q, double gap, double run)
    {
        double clearance = Max(0, p.Y - Height(p.X, p.Z));
        int steps = Clamp((int)Ceiling(run / (1.25 * Pitch)), 1, 6);
        for (int j = 1; j <= steps; ++j)
        {
            double step = gap;
            if (j < steps)
            {
                var point = p.Lerp(q, (float)j / steps);
                step = point.Y - Height(point.X, point.Z);
            }
            if (step <= 0) return (j - 1 + clearance / Max(.00001, clearance - step)) / steps;
            clearance = step;
        }
        return -1;
    }

    public double Fly(GrainWorld world, double clock, Vector3 wind, double tossed)
    {
        int alive = 0;
        for (int i = 0; i < world.Count; ++i)
        {
            ref var m = ref world.Movement[i];
            ref var load = ref world.Loads[i];
            double t = clock - m.Update;
            if (t >= .032)
            {
                var p = m.Position;
                var v = m.Velocity;
                var q = load.Predict(m, t, wind, Flooded, out var dv, out bool immersed, SkyOffset);
                if (immersed) load.Moisture = 1;
                m.Age += t;
                m.Update = clock;
                double gap = q.Y - Height(q.X, q.Z);
                double run = new Vector2(q.X - p.X, q.Z - p.Z).Length();
                double fraction = gap <= 0 || v.Y < 1 && gap < run * .9 ? Crossing(p, q, gap, run) : -1;
                if (fraction >= 0 || m.Age >= (immersed ? 8 : 2))
                {
                    float f = fraction < 0 ? 1 : (float)fraction;
                    var hit = p.Lerp(q, f);
                    var incident = v + dv * f;
                    var at = new Vector2(hit.X, hit.Z) / (float)Pitch;
                    double landed = load.Amount;
                    var spread = load.Spread;
                    if (immersed && hit.Y <= Surf.Waterline(hit.X, hit.Z, clock + SkyOffset, Flooded))
                    {
                        SettleSediment(at, landed, spread, m.Age);
                        tossed -= landed;
                        continue;
                    }
                    var n = Normal(hit.X, hit.Z, Pitch);
                    var tangent = incident.Slide(n);
                    bool skipped = false;
                    if (!load.Bounced && m.Age < 1.85 && incident.LengthSquared() > 14)
                    {
                        double approach = Max(0, -incident.Dot(n));
                        double skip = .27 * Smooth(1.8, 6.5, tangent.Length()) * (1 - load.Moisture);
                        if (skip > .02 && approach > .35)
                        {
                            skipped = load.Bounced = true;
                            load.Amount *= skip;
                            landed -= load.Amount;
                            if (load.Fineness >= 0) load.Fineness = Mix(load.Fineness, 1, .55);
                            m.Position = new(hit.X, (float)(Height(hit.X, hit.Z) + .018), hit.Z);
                            m.Velocity = tangent * .52f + n * (float)Min(1.4, .25 + approach * .21);
                            load.Spread *= .46f;
                        }
                    }
                    Impact(at, landed, spread, new(tangent.X, tangent.Z), 1 - load.Moisture);
                    tossed -= landed;
                    if (!skipped) continue;
                }
                else
                {
                    m.Position = q;
                    m.Velocity = v + dv;
                }
            }
            world.Keep(i, alive++);
        }
        world.Trim(alive);
        return tossed;
    }
}
