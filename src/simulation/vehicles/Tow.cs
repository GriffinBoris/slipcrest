#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

/// <summary>The hook-up of two machines and what it tells their riders. TowLine draws it.</summary>
public partial class Tow : RefCounted
{
    public const double MAX_DISTANCE = 9.144;
    public const double MAX_SPEED = 1.34112;
    public const double MAX_FORCE = 8200.0;
    public static readonly GArray TIE_FRONT = new GArray
    {
        new Vector3(0.0f, 1.022f, .515f),
        new Vector3(0.0f, .521f, 1.104f),
        new Vector3(0.0f, .517f, 1.485f),
        new Vector3(0.0f, .565f, .922f),
        new Vector3(0, .534f, 1.683f),
        new Vector3(0, .638f, 2.336f)
    };
    public static readonly GArray TIE_BACK = new GArray
    {
        new Vector3(0.0f, .946f, -.924f),
        new Vector3(0.0f, .504f, -1.014f),
        new Vector3(0.0f, .399f, -1.525f),
        new Vector3(0.0f, .672f, -1.019f),
        new Vector3(0, .49f, -1.685f),
        new Vector3(0, .561f, -2.346f)
    };
    public static readonly GArray TIE_SIDE = new GArray
    {
        new Vector3(.157f, .608f, .227f),
        new Vector3(.436f, .287f, .081f),
        new Vector3(.415f, .79f, .108f),
        new Vector3(.444f, .264f, .06f),
        new Vector3(.857f, .426f, .15f),
        new Vector3(1.049f, .55f, .21f)
    };
    public bool attached = false;
    public RecoveryStrap strap = new RecoveryStrap();
    public string reason = "";
    public double span
    {
        get => strap.Span;
    }
    public double pull
    {
        get => strap.Pull;
        set => strap.Pull = value;
    }
    public double resting
    {
        get => strap.Resting;
        set => strap.Resting = value;
    }
    public double tension
    {
        get => strap.Tension;
        set => strap.Tension = value;
    }
    public bool winding
    {
        get => strap.Winding;
        set => strap.Winding = value;
    }
    private GArray _pair = new GArray();
    public GArray pair
    {
        get => _pair;
        set
        {
            _pair = value;
            (First, Second) = (value[0].As<Machine>(), value[1].As<Machine>());
        }
    }
    internal Machine First, Second;
    public GArray pins = new GArray { Vector3.Zero, Vector3.Zero };

    public void release()
    {
        if (First != null) First.tow_load = Second.tow_load = 0.0;
        First = Second = null;
        _pair = new GArray();
        attached = false;
        strap.Release();
        reason = "";
    }

    // Both hooks in the world.
    internal (Vector3 Start, Vector3 End) Ends() =>
        (First.p + First.basis * pins[0].AsVector3(), Second.p + Second.basis * pins[1].AsVector3());

    public void _unhook(string message)
    {
        release();
        reason = message;
    }

    public Vector3 _tie(Machine m, Vector3 toward)
    {
        // Keep the chosen tie fixed to the chassis even when turning round.
        Vector3 local = m.basis.Transposed() * toward;
        Vector3 pin = local.Z > 0.0 ? TIE_FRONT[m.kind].AsVector3() : TIE_BACK[m.kind].AsVector3();
        if (Math.Abs(local.X) > 1.55 * Math.Abs(local.Z))
        {
            pin = TIE_SIDE[m.kind].AsVector3();
            pin.X *= (float)Math.Sign(local.X);
        }
        return pin - Vector3.Up * (float)m.com;
    }

    public string toggle(GArray riders, int requesting_index)
    {
        if (attached)
        {
            release();
            return "Tow strap released";
        }
        if (riders.Count != 2 || !new GArray { 0, 1 }.Contains(requesting_index))
        {
            return "Tow requires two riders";
        }
        Machine a = riders[0].As<Machine>();
        Machine b = riders[1].As<Machine>();
        Vector3 line = b.p - a.p;
        if (a.disabled > 0.0 || b.disabled > 0.0)
        {
            return "Recover both vehicles first";
        }
        if (!a.grounded || !b.grounded || Math.Min(a.basis.Y.Y, b.basis.Y.Y) < .53)
        {
            return "Land both vehicles to attach";
        }
        if (line.Length() > MAX_DISTANCE)
        {
            return "Move within 30 ft to attach";
        }
        if (Math.Max(a.v.Length(), b.v.Length()) > MAX_SPEED)
        {
            return "Slow both vehicles below 3 mph";
        }
        pins[0] = _tie(a, line);
        pins[1] = _tie(b, -line);
        Vector3 start = a.p + a.basis * pins[0].AsVector3();
        Vector3 end = b.p + b.basis * pins[1].AsVector3();
        if (start.DistanceTo(end) < .52 || line.Dot(end - start) <= 0.0)
        {
            return "Leave a little space between vehicles";
        }
        strap.Route(a.sand.soil, start, end);
        // Pay out enough webbing for this gap, with a small run-up before it loads.
        resting = span + Math.Clamp(span * .091, .21, .48);
        pair = riders.Duplicate();
        attached = true;
        reason = "";
        return "Tow strap attached  •  Ease onto the throttle";
    }

    public bool _valid(GArray riders)
    {
        if (!attached)
        {
            return false;
        }
        if (riders.Count != 2 || First != riders[0].As<Machine>() || Second != riders[1].As<Machine>())
        {
            release();
            return false;
        }
        if (First.disabled > 0.0 || Second.disabled > 0.0)
        {
            _unhook("Tow strap released after crash");
            return false;
        }
        return true;
    }

    public void step(GArray riders, double dt)
    {
        if (!_valid(riders) || dt <= 0.0)
        {
            return;
        }
        var strapResult = strap.Step(First.sand.soil, First.physics, Second.physics, pins[0].AsVector3(), pins[1].AsVector3(), dt, MAX_FORCE);
        if (strapResult == 1)
        {
            _unhook("Tow strap snapped  •  Reconnect at rest");
        }
        else if (strapResult == 2)
        {
            _unhook("Tow strap snapped  •  Pull more gently");
        }
    }
}
