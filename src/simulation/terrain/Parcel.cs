using Godot;

namespace Slipcrest.Simulation.Terrain;

// Serializable view of a grain packet. Live launches allocate no Godot objects.
public partial class Parcel : RefCounted
{
    internal Motion Motion;
    internal Load Load = new() { Fineness = -1 };
    public Vector3 pos { get => Motion.Position; set => Motion.Position = value; }
    public Vector3 velocity { get => Motion.Velocity; set => Motion.Velocity = value; }
    public double amount { get => Load.Amount; set => Load.Amount = value; }
    public Vector2 spread { get => Load.Spread; set => Load.Spread = value; }
    public double update { get => Motion.Update; set => Motion.Update = value; }
    public double age { get => Motion.Age; set => Motion.Age = value; }
    public double moisture { get => Load.Moisture; set => Load.Moisture = value; }
    public bool bounced { get => Load.Bounced; set => Load.Bounced = value; }
    public double fineness { get => Load.Fineness; set => Load.Fineness = value; }
    public Vector3 acceleration(Vector3 wind) => Load.Acceleration(velocity, wind);
}

internal struct Motion
{
    internal Vector3 Position, Velocity;
    internal double Update, Age;
}

internal struct Load
{
    internal double Amount, Moisture, Fineness;
    internal Vector2 Spread;
    internal bool Bounced;

    internal readonly Vector3 Acceleration(Vector3 velocity, Vector3 wind)
    {
        double factor = Fineness < 0 ? .13 : .064 + .132 * Fineness;
        double area = Fineness < 0 ? .12 - .049 * Moisture : (.079 + .082 * Fineness) * (1 - .41 * Moisture);
        var relative = velocity - wind * (float)factor;
        return Vector3.Down * 9.81f - relative * (float)(area * relative.Length());
    }

    // Optical prediction and the physical 30 Hz integrator must take the
    // same path, including the fraction of the step below the waterline.
    internal readonly Vector3 Predict(in Motion m, double dt, Vector3 wind, bool flooded, out Vector3 delta, out bool immersed, double offset = 0)
    {
        const double densityRatio = 1.65, gravity = 9.81;
        var p = m.Position;
        var v = m.Velocity;
        double above = p.Y - Surf.Waterline(p.X, p.Z, m.Update + offset, flooded);
        immersed = above <= 0;
        if (!immersed)
        {
            var dv = Acceleration(v, wind) * (float)dt;
            var q = p + (v + .5f * dv) * (float)dt;
            delta = dv;
            double next = q.Y - Surf.Waterline(q.X, q.Z, m.Update + dt + offset, flooded);
            if (next >= 0) return q;
            float fraction = double.IsFinite(above) ? (float)(above / (above - next)) : 1;
            p = p.Lerp(q, fraction);
            v += dv * fraction;
            dt *= 1 - fraction;
            immersed = true;
        }

        // Ferguson & Church (2004), natural grains in water at 20 C.
        // A packet stands for disturbed 2–8 mm aggregates. Calibrate
        // quadratic drag from its terminal speed under submerged gravity.
        // Split gravity around the exact drag-only velocity and distance
        // solution. A fast tread ejection sheds much more speed per metre
        // than a particle already settling near its terminal speed.
        double diameter = Fineness < 0 ? .005 : .008 - .006 * Fineness;
        double fall = densityRatio * gravity * diameter * diameter
            / (18e-6 + System.Math.Sqrt(.75 * densityRatio * gravity * diameter * diameter * diameter));
        const double submerged = gravity * densityRatio / (1 + densityRatio);
        double drag = submerged / (fall * fall);
        int steps = System.Math.Clamp((int)System.Math.Ceiling(dt * 89.999), 1, 12);
        double h = dt / steps;
        float kick = (float)(.5 * h * submerged);
        var travel = Vector3.Zero;
        for (int i = 0; i < steps; i++)
        {
            v.Y -= kick;
            double r = drag * h * v.Length();
            travel += v * (float)(h * (r > 1e-7 ? System.Math.Log(1 + r) / r : 1));
            v /= (float)(1 + r);
            v.Y -= kick;
        }
        delta = v - m.Velocity;
        return p + travel;
    }
}
