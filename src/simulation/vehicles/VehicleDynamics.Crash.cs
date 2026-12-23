using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    private static readonly double[] Roof = [1.18, 1.10, 1.51, 1.02, 1.835, 2.01];
    private readonly Vector3[] _shell = new Vector3[8];
    private readonly Stop[] _scrapes = new Stop[12];
    private int _scrapeCount;
    public Vector3 BodyContact { get; set; }
    public Vector3 Scrub { get; set; }

    public void Cage(double radius, double reach, double com)
    {
        int n = 0;
        for (int side = -1; side <= 1; side += 2)
            for (int end = -1; end <= 1; end += 2)
            {
                _shell[n++] = new((float)(side * radius * .58), (float)(.23 - com), (float)(end * reach * .74));
                _shell[n++] = new((float)(side * radius * .69), (float)(Roof[_kind] - com), (float)(end * reach * .5));
            }
    }

    private void Scrape(SandSimulation sand, Vector3 arm)
    {
        var p = Position + arm;
        double depth = sand.Height(p.X, p.Z) - p.Y;
        if (depth < -.005) return;
        var n = sand.Normal(p.X, p.Z);
        var local = Velocity + Spin.Cross(arm);
        double spread = .65 * Smooth(6, 24, local.Slide(n).Length());
        if (spread > 0) n = n.Lerp(sand.Support(p.X, p.Z), (float)spread).Normalized();
        _scrapes[_scrapeCount++] = new(arm, n, Max(0, depth * n.Y));
        if (local.LengthSquared() > Scrub.LengthSquared())
        {
            Scrub = local;
            BodyContact = p;
        }
    }

    // The cage, bars and tires are a single rigid body after ejection.
    // Reuse the fixed contact array across iterations and subsequent ticks.
    public Basis Tumble(SandSimulation sand, double dt, double drag, bool caged)
    {
        var basis = _body.Basis;
        double mass = _body.Mass;
        var v = Velocity;
        v.Y = (float)(v.Y - 9.81 * dt);
        Velocity = v * (float)(1 - drag * v.Length() * dt / mass);
        Rpm = Mathf.MoveToward(Rpm, 1100, dt * 9000);
        Omega = Rpm / RpmPerRad;
        _scrapeCount = 0;
        Scrub = default;
        foreach (var local in _shell) Scrape(sand, basis * local);
        foreach (var w in _wheels)
        {
            w.compression = Mathf.MoveToward(w.compression, 0, dt * 1.2);
            w.speed = Mathf.MoveToward(w.speed, 0, dt * 54);
            w.angle = Mathf.Wrap(w.angle + w.speed * dt, -PI, PI);
            var center = basis * (w.anchor + Vector3.Up * (float)w.compression);
            var n = sand.Support((double)Position.X + center.X, (double)Position.Z + center.Z);
            var down = -n.Slide(basis.X).Normalized();
            var rim = basis.X * Sign(n.Dot(basis.X)) * (float)w.width * .5f;
            Scrape(sand, center + down * (float)w.radius - rim);
        }
        var impulses = Vector3.Zero;
        for (int iteration = 0; iteration < 3; ++iteration)
            for (int i = 0; i < _scrapeCount; ++i)
            {
                var (arm, n, depth) = _scrapes[i];
                var velocity = Velocity + Spin.Cross(arm);
                double closing = Min(.41, .125 * depth / dt) - velocity.Dot(n);
                if (closing <= 0) continue;
                var axis = _body.Angular(arm.Cross(n));
                double impulse = closing / (1 / mass + axis.Dot(arm.Cross(n)));
                impulses += n * (float)(impulse / mass);
                Velocity += n * (float)(impulse / mass);
                Spin += axis * (float)impulse;
                var slide = (Velocity + Spin.Cross(arm)).Slide(n);
                var tangent = slide.Normalized();
                axis = _body.Angular(arm.Cross(tangent));
                double friction = Min((caged ? .56 : .72) * impulse, slide.Length() / (1 / mass + axis.Dot(arm.Cross(tangent))));
                Velocity -= tangent * (float)(friction / mass);
                Spin -= axis * (float)friction;
            }
        if (!impulses.IsZeroApprox())
        {
            var n = impulses.Normalized();
            double shock = impulses.Length();
            double skid = Scrub.Slide(n).Length();
            n = n.Lerp(sand.Support(Position.X, Position.Z), (float)(.86 * Smooth(3, 14, skid))).Normalized();
            Velocity -= n * Max(0, Velocity.Dot(n)) * (float)(1 - Exp(-.38 * shock));
            Spin *= (float)Exp(-.087 * shock);
            double speed = Scrub.Length();
            if (speed > 1.5)
                sand.Imprint(BodyContact, BodyContact - Scrub.Slide(n) * (float)dt, .2, .65, Min(5, speed * .5),
                    dt, 0, .34, 0, Vector2.Up, 0, 0, .5, 0, 0, 0, 0, 0);
        }
        Position += Velocity * (float)dt;
        Spin = Spin.LimitLength(12) * (float)(1 - dt * (_scrapeCount > 0 ? 1.5 : .09));
        if (Spin.LengthSquared() > .000001)
            basis = (new Basis(Spin.Normalized(), (float)(Spin.Length() * dt)) * basis).Orthonormalized();
        return basis;
    }
}
