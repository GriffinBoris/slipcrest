using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Rendering.Terrain;

/// <summary>World-space impulses for the water surface. They are read-only
/// observations of the machines and never feed forces or mass back to the bed.</summary>
internal sealed class WakeHistory
{
    // Each machine leaves one pulse per tire and one for its bow. Waves are gone
    // after four seconds. The foam behind them stays for the rest.
    internal const int Rate = 30, PerFrame = 10 * 5, Waves = 4, Seconds = 8;
    // The newest pulses come first, so only the oldest foam of a crowd is lost.
    internal const int Batch = 6400;
    // Keep the entire instant replay, including the approach to its first frame.
    private const int Capacity = (Rate * (Seconds + 12) + 2) * PerFrame;
    private readonly record struct Pulse(double Time, float X, float Z, Vector2 Axis, float Speed, float Wave, float Silt,
        float Foam, float Girth);
    private readonly Pulse[] _pulses = new Pulse[Capacity];
    private int _write, _thisFrame;
    private double _last = double.NegativeInfinity;
    internal int Count { get; private set; }

    internal void Clear()
    {
        _last = double.NegativeInfinity;
        _write = _thisFrame = Count = 0;
    }

    internal bool Due(double time)
    {
        if (time < _last) Clear();
        if (time - _last < 1d / Rate - 1e-6) return false;
        _last = time;
        _thisFrame = 0;
        return true;
    }

    // Linear dispersion at the dominant wavelength of a tire disturbance.
    // Bounded at depth and tends to sqrt(g*h) in shallow water.
    internal static float Celerity(double depth)
    {
        const double k = Tau / 2.4;
        return (float)Sqrt(VehicleDynamics.Gravity * Tanh(k * Max(0, depth)) / k);
    }

    internal void Sample(VehicleDynamics body, double? seaTime = null)
    {
        if (_thisFrame >= PerFrame) return;
        if (seaTime.HasValue)
        {
            if (body.Position.Z > Coast.Blend + 5 || body.Position.Y is > 5 or < -4) return;
        }
        else if (Abs(body.Position.X - Wash.X) > Wash.Radius + 5 ||
                 Abs(body.Position.Z - Wash.Z) > Wash.Radius / Wash.Aspect + 5) return;
        double share = body.Mass * VehicleDynamics.Gravity / body.Wheels.Length;
        double heft = Pow(share / 900, .33);
        Bow(body, seaTime, heft);
        foreach (var tire in body.Wheels)
        {
            var arm = body.Orientation * (tire.anchor + Vector3.Up * (float)tire.compression);
            var hub = body.Position + arm;
            var point = tire.contact ? tire.hit : hub - Vector3.Up * (float)tire.radius;
            // A tire can plane over the bed with its tread still in the water.
            // Only a real ground contact contributes suspended solids.
            double bed = point.Y + (tire.contact ? tire.sink : 0);
            double depth = seaTime is { } t ? Surf.Level(point.X, point.Z, t) - bed :
                Wash.Sample(point.X, point.Z, bed).Depth;
            if (depth < .003) continue;
            var velocity = body.Velocity + body.Spin.Cross(arm);
            var motion = new Vector2(velocity.X, velocity.Z);
            double speed = motion.Length();
            double spin = Abs(tire.speed * tire.radius);
            double impact = Max(0, -velocity.Y);
            double agitation = Max(speed, Max(.33 * spin, impact * 1.4));
            if (agitation <= .24) continue;
            double immersion = Smooth(.003, Min(.25, .68 * tire.radius), depth);
            double width = Clamp(tire.width / .28, .38, 1.6);
            double swept = Clamp(agitation / 20, 0, 1.8);
            double wave = immersion * width * swept * (.6 + .4 * Smooth(.24, 4, agitation));
            // A tire that skims is barely wet, but the water it throws aside
            // still carries its share of the machine.
            double carried = Min(1, 330 * speed * speed * tire.width * Min(depth, tire.radius) / share);
            wave = Max(wave, .8 * carried * heft * Smooth(4, 12, speed));
            double paddle = tire.front ? 0 : Smooth(2, 14, spin - speed) * Smooth(.01, .1, depth);
            double foam = Max(.75 * carried * Smooth(5, 14, speed), paddle) * heft;
            double load = Clamp(tire.force / share, 0, 1.5);
            double scour = tire.contact ? Smooth(.002, .075, depth) *
                (.24 + .76 * Smooth(.1, 1.2, load)) * (.25 + .75 * Smooth(.5, 10, tire.slip)) : 0;
            double silt = width * swept * scour * (.4 + .6 * tire.loose);
            Add(new(_last, point.X, point.Z, speed > .2 ? motion / (float)speed : Vector2.Down, Celerity(depth),
                (float)wave, (float)silt, (float)foam, (float)(.8 + .35 * width)));
        }
    }

    // A frame that ploughs through the water pushes a broad wave ahead of it.
    private void Bow(VehicleDynamics body, double? seaTime, double heft)
    {
        var at = body.Position + body.Orientation.Z * (float)(.5 * body.Wheelbase);
        double level = seaTime is { } t ? Surf.Level(at.X, at.Z, t) : Wash.Level;
        double draft = body.Draft(level);
        var motion = new Vector2(body.Velocity.X, body.Velocity.Z);
        double speed = motion.Length();
        if (draft <= .01 || speed < .5) return;
        double wave = Smooth(0, .3, draft) * Min(1.5, speed / 5) * heft;
        Add(new(_last, at.X, at.Z, motion / (float)speed, Celerity(1), (float)wave, 0,
            (float)(.6 * wave * Smooth(2, 7, speed)), (float)(1.1 + body.BodyRadius)));
    }

    private void Add(in Pulse pulse)
    {
        if (_thisFrame >= PerFrame || !(pulse.Wave + pulse.Silt + pulse.Foam >= .001f)) return;
        ++_thisFrame;
        _pulses[_write] = pulse;
        _write = (_write + 1) % Capacity;
        if (Count < Capacity) ++Count;
    }

    // The wash fits on a single fixed canvas. Both cameras on the coast
    // sample the same impulses on smaller, movable sections of the grid.
    internal const int Width = 960, Height = 672, Stride = 16;
    internal const float PixelsPerMetre = 3.2f;
    internal static Vector2 Scale => new(PixelsPerMetre / Width, PixelsPerMetre / Height);

    internal int Write(double time, Span<float> target) =>
        Write(time, target, new(Wash.X, Wash.Z), new(Width, Height), PixelsPerMetre);

    // Each instance has two affine rows, then foam, girth and reach, then age,
    // speed, energy and sediment.
    internal int Write(double time, Span<float> target, Vector2 center, Vector2I pixels, float pitch)
    {
        int n = 0, index = _write;
        float w = pixels.X * .5f, h = pixels.Y * .5f;
        for (int i = 0; i < Count && n < Batch; ++i)
        {
            if (--index < 0) index = Capacity - 1;
            ref readonly var pulse = ref _pulses[index];
            double age = time - pulse.Time;
            if (age < 0) continue;
            if (age >= Seconds) break;
            float x = (pulse.X - center.X) * pitch;
            float y = (pulse.Z - center.Y) * pitch;
            // Old foam changes slowly. Draw every other pulse at twice the weight.
            bool foam = age >= Waves;
            if (foam && (pulse.Foam < .01f || ((long)Round(pulse.Time * Rate) & 1) != 0)) continue;
            float reach = foam ? pulse.Girth * (1.1f + .32f * (float)age) : 1.75f * pulse.Girth + pulse.Speed * (float)age;
            float size = 2 * pitch * reach;
            if (Abs(x) > w + size * .5f || Abs(y) > h + size * .5f) continue;
            var slot = target.Slice(n * Stride, Stride);
            // Orient the crests across the instantaneous sweep, including a slide.
            slot[0] = slot[5] = pulse.Axis.Y * size;
            slot[1] = pulse.Axis.X * size;
            slot[4] = -slot[1];
            slot[2] = slot[6] = 0;
            slot[3] = w + x;
            slot[7] = h + y;
            slot[8] = foam ? 2 * pulse.Foam : pulse.Foam;
            slot[9] = pulse.Girth;
            slot[10] = reach;
            slot[11] = 0;
            slot[12] = (float)age;
            slot[13] = pulse.Speed;
            slot[14] = pulse.Wave;
            slot[15] = pulse.Silt;
            ++n;
        }
        return n;
    }
}
