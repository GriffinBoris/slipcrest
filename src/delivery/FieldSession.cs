using Godot;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Delivery;

public partial class FieldSession : RefCounted
{
    private const double Duration = 60;
    private double _launch;
    private bool _measuring;
    private Vector2 _origin;
    private float _radius;
    public double Peak { get; private set; }
    public double Sixty { get; private set; }
    public double Remaining { get; private set; } = Duration;
    public double FreeTime { get; private set; }
    public int Tags { get; private set; }
    public double Shield { get; private set; }
    public bool Chasing { get; private set; } = true;
    public string Result { get; private set; } = "";

    public void ResetSpeed()
    {
        Peak = Sixty = _launch = 0;
        _measuring = false;
    }

    public void Measure(VehicleDynamics m, RaceRun run, double dt)
    {
        run.Style(m, dt);
        double speed = DeliveryRoute.Flat(m.Velocity).Length() * 2.2369363;
        Peak = Max(Peak, speed);
        if (!_measuring && speed < 1.2 && m.Throttle > .008)
        {
            _measuring = true;
            _launch = 0;
        }
        if (!_measuring) return;
        _launch += dt;
        if (speed >= 60)
        {
            Sixty = Sixty == 0 ? _launch : Min(Sixty, _launch);
            _measuring = false;
        }
        else if (speed < .12 && m.Throttle < .1) _measuring = false;
    }

    public void ResetTag(DeliveryRoute route, Vector2 origin, float radius)
    {
        _origin = origin;
        _radius = radius;
        Remaining = Duration;
        FreeTime = Shield = 0;
        Chasing = true;
        Tags = 0;
        Result = "";
        route.tagging = true;
        route.truck_pos = origin + new Vector2(0, 19);
        route.truck_dir = Vector2.Down;
        route.truck_speed = 6;
        route.waiting = false;
    }

    public void Tag(DeliveryRoute route, double dt, Vector2 p, Vector2 velocity, double height)
    {
        if (Remaining <= 0) return;
        double step = Min(dt, Remaining);
        Remaining = Max(0, Remaining - step);
        Shield = Max(0, Shield - step);
        if (!Chasing) FreeTime += step;
        var gap = p - route.truck_pos;
        var offset = route.truck_pos - _origin;
        double angle = Remaining * .53;
        var axis = route.truck_dir;
        var aim = gap + velocity.LimitLength(25) * (float)Clamp(gap.Length() * .023, 0, .65);
        if (Chasing)
        {
            var away = -gap.Normalized();
            var edge = offset.Normalized();
            aim = away * 1.15f + away.Orthogonal() * .58f * (float)Sin(angle) + Vector2.FromAngle((float)angle) * .6f;
            aim = aim.Lerp(-edge + edge.Orthogonal() * .62f, (float)Smooth(35, 69, offset.Length()));
        }
        double change = axis.AngleTo(aim);
        axis = axis.Rotated((float)Clamp(change, -step * 2.15, step * 2.15));
        double want = (Chasing ? 12.8 : 21.1) * (1 - .68 * Smooth(.45, 2.52, Abs(change)));
        route.truck_speed = Mathf.MoveToward(route.truck_speed, want, dt * 10.5);
        route.truck_dir = axis;
        route.truck_pos = _origin + (offset + axis * (float)route.truck_speed * (float)step).LimitLength(_radius - 3);
        route.spin += step * route.truck_speed;
        if (gap.Length() < 3.45 && height < 2.22 && Shield <= 0)
        {
            Tags++;
            Chasing = !Chasing;
            Shield = 2.7;
            route.notice = Chasing ? "You're it!" : "Tagged!   /   Get away";
            route.cooldown = 1.48;
        }
        if (Remaining > 0) return;
        string result = FreeTime > Duration * .5 ? "You win" : Abs(FreeTime - Duration * .5) < .001 ? "Tie" : "Truck wins";
        Result = FormattableString.Invariant($"{result}    /    {FreeTime:F1} s free    /    {Tags} tags");
        route.truck_speed = 0;
    }
}
