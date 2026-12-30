using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class RecoveryStrap : RefCounted
{
    private const int Segments = 16;
    private readonly Vector3[] _path = new Vector3[Segments + 1];
    private readonly double[] _fraction = new double[Segments + 1];
    private int _count;
    private double _overload;
    public double Span { get; private set; }
    public double Pull { get; set; }
    public double Tension { get; set; }
    public double Resting { get; set; }
    public bool Winding { get; set; }

    public void Release()
    {
        Pull = Tension = Resting = Span = _overload = 0;
        Winding = false;
        _count = 0;
    }

    // Trace the upper hull in a vertical section. The line can pull over
    // the lip of a dune and change direction independently at both hooks.
    public void Route(SandSimulation sand, Vector3 start, Vector3 end)
    {
        _count = 0;
        for (int i = 0; i <= Segments; ++i)
        {
            double f = i / (double)Segments;
            var p = start.Lerp(end, (float)f);
            if (i > 0 && i < Segments) p.Y = (float)(sand.Height(p.X, p.Z, p.Y) + .026);
            while (_count > 1)
            {
                int prev = _count - 2;
                double t = (_fraction[prev + 1] - _fraction[prev]) / (f - _fraction[prev]);
                if (_path[prev + 1].Y > Mix(_path[prev].Y, p.Y, t)) break;
                --_count;
            }
            _fraction[_count] = f;
            _path[_count++] = p;
        }
        Span = 0;
        for (int i = 1; i < _count; ++i) Span += _path[i].DistanceTo(_path[i - 1]);
    }

    private static Vector3 Response(VehicleDynamics body, Vector3 arm, Vector3 dir) =>
        body.Orientation * ((body.Orientation.Transposed() * arm.Cross(dir)) / body.Inertia);

    // 0 attached, 1 beyond safe extension, 2 sustained overload.
    public int Step(SandSimulation sand, VehicleDynamics a, VehicleDynamics b, Vector3 pinA, Vector3 pinB,
        double dt, double limit)
    {
        var armA = a.Orientation * pinA;
        var armB = b.Orientation * pinB;
        Route(sand, a.Position + armA, b.Position + armB);
        if (Winding)
        {
            if (Span < 1.6 || Resting <= 1.5) Winding = false;
            else if (Tension < .7 && Max(a.Velocity.Length(), b.Velocity.Length()) < 3) Resting = Max(1.5, Resting - dt * .67);
        }
        double extension = Span - Resting;
        if (extension > Max(.86, Resting * .41)) return 1;
        a.TowLoad = b.TowLoad = Pull = 0;
        if (extension > 0)
        {
            var da = _path[0].DirectionTo(_path[1]);
            var db = _path[_count - 1].DirectionTo(_path[_count - 2]);
            double rate = -(double)(a.Velocity + a.Spin.Cross(armA)).Dot(da) - (b.Velocity + b.Spin.Cross(armB)).Dot(db);
            var spinA = Response(a, armA, da);
            var spinB = Response(b, armB, db);
            double inverse = 1 / a.Mass + 1 / b.Mass;
            inverse += (double)spinA.Dot(armA.Cross(da)) + spinB.Dot(armB.Cross(db));
            // Integrate the axial speed implicitly so the same progressive
            // spring works for both the light bike and the two-ton truck.
            double strain = extension / Max(2.1, Resting);
            double stiffness = (15400 + 29800 * strain) / Max(2.1, Resting);
            double damping = 1.22 * Sqrt(stiffness / inverse) * Smooth(0, .043, strain);
            double resistance = damping + dt * stiffness;
            Pull = Clamp((extension * stiffness + rate * resistance) / (1 + resistance * inverse * dt), 0, limit);
            double impulse = Pull * dt;
            a.Velocity += da * (float)(impulse / a.Mass);
            b.Velocity += db * (float)(impulse / b.Mass);
            a.Spin += spinA * (float)impulse;
            b.Spin += spinB * (float)impulse;
            a.TowLoad = Min(1, Pull / (a.Mass * 9.81 * .8));
            b.TowLoad = Min(1, Pull / (b.Mass * 9.81 * .8));
        }
        _overload = Max(0, _overload + dt * (Pull >= limit ? 1 : -2));
        if (_overload > .055) return 2;
        Tension = Mix(Tension, Pull / limit, 1 - Exp(-dt * 24));
        return 0;
    }

    // Data for the ribbon mesh. Rendering never advances tension or reeling.
    public Vector3[] Ribbon(SandSimulation sand, Vector3 start, Vector3 end, Vector3 across, int samples)
    {
        Route(sand, start, end);
        double sag = Sqrt(Max(0, Resting - Span) * Max(.01, Span) * .375);
        var mid = start.Lerp(end, .5f);
        double dip = Min(sag, Max(0, mid.Y - sand.Height(mid.X, mid.Z, mid.Y) - .05));
        double bow = Sqrt(Max(0, sag * sag - dip * dip));
        var points = new Vector3[samples + 1];
        int section = 1;
        for (int i = 0; i <= samples; ++i)
        {
            double f = i / (double)samples;
            while (_fraction[section] < f) ++section;
            double t = (f - _fraction[section - 1]) / (_fraction[section] - _fraction[section - 1]);
            double bend = 4 * f * (1 - f);
            var p = _path[section - 1].Lerp(_path[section], (float)t) + across * (float)(bow * bend);
            if (i > 0 && i < samples) p.Y = (float)Max(sand.Height(p.X, p.Z, start.Y) + .035, p.Y - bend * dip);
            points[i] = p - start;
        }
        return points;
    }
}
