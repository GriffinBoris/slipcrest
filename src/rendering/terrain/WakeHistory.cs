using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Rendering.Terrain;

/// <summary>World-space impulses for the water surface. They are read-only
/// observations of the tires and never feed forces or mass back to the bed.</summary>
internal sealed class WakeHistory
{
    internal const int Rate = 30, PerFrame = 10 * 4, Seconds = 4;
    internal const int Batch = (Rate * Seconds + 1) * PerFrame;
    // Keep the entire instant replay, including the approach to its first frame.
    private const int Capacity = (Rate * (Seconds + 12) + 2) * PerFrame;
    private readonly record struct Pulse(double Time, float X, float Z, Vector2 Axis, float Speed, float Wave, float Silt);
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

    internal void Sample(VehicleDynamics body)
    {
        if (_thisFrame >= PerFrame || Abs(body.Position.X - Wash.X) > Wash.Radius + 5 ||
            Abs(body.Position.Z - Wash.Z) > Wash.Radius / Wash.Aspect + 5) return;
        foreach (var tire in body.Wheels)
        {
            var arm = body.Orientation * (tire.anchor + Vector3.Up * (float)tire.compression);
            var hub = body.Position + arm;
            var point = tire.contact ? tire.hit : hub - Vector3.Up * (float)tire.radius;
            // A tire can plane over the bed with its tread still in the water.
            // Only a real ground contact contributes suspended solids.
            var wet = Wash.Sample(point.X, point.Z, point.Y + (tire.contact ? tire.sink : 0));
            if (wet.Depth < .003) continue;
            var velocity = body.Velocity + body.Spin.Cross(arm);
            var motion = new Vector2(velocity.X, velocity.Z);
            double speed = motion.Length();
            double spin = Abs(tire.speed * tire.radius);
            double impact = Max(0, -velocity.Y);
            double agitation = Max(speed, Max(.33 * spin, impact * 1.4));
            if (agitation <= .24) continue;
            double immersion = Smooth(.003, Min(.25, .68 * tire.radius), wet.Depth);
            double width = Clamp(tire.width / .28, .38, 1.6);
            double swept = Clamp(agitation / 20, 0, 1.8);
            double wave = immersion * width * swept * (.6 + .4 * Smooth(.24, 4, agitation));
            double load = Clamp(tire.force * body.Wheels.Length / (body.Mass * VehicleDynamics.Gravity), 0, 1.5);
            double scour = tire.contact ? Smooth(.002, .075, wet.Depth) *
                (.24 + .76 * Smooth(.1, 1.2, load)) * (.25 + .75 * Smooth(.5, 10, tire.slip)) : 0;
            double silt = width * swept * scour * (.4 + .6 * tire.loose);
            if (wave + silt < .001 || !double.IsFinite(wave + silt)) continue;
            _pulses[_write] = new(_last, point.X - Wash.X, point.Z - Wash.Z,
                speed > .2 ? motion / (float)speed : Vector2.Down, Celerity(wet.Depth),
                (float)wave, (float)silt);
            _write = (_write + 1) % Capacity;
            if (Count < Capacity) ++Count;
            if (++_thisFrame == PerFrame) return;
        }
    }

    // One shared canvas for both views. The mesh contains a unit square.
    // Each instance has two affine rows, then age, speed, energy and sediment.
    internal const int Width = 960, Height = 672, Stride = 12;
    private const float PixelsPerMetre = 3.2f;
    internal static Vector2 Scale => new(PixelsPerMetre / Width, PixelsPerMetre / Height);

    internal int Write(double time, Span<float> target)
    {
        int n = 0, index = _write;
        for (int i = 0; i < Count && n < Batch; ++i)
        {
            if (--index < 0) index = Capacity - 1;
            ref readonly var pulse = ref _pulses[index];
            double age = time - pulse.Time;
            if (age < 0) continue;
            if (age >= Seconds) break;
            var slot = target.Slice(n * Stride, Stride);
            float size = 2 * PixelsPerMetre * (1.75f + pulse.Speed * (float)age);
            // Orient the crests across the instantaneous sweep, including a slide.
            slot[0] = slot[5] = pulse.Axis.Y * size;
            slot[1] = pulse.Axis.X * size;
            slot[4] = -slot[1];
            slot[2] = slot[6] = 0;
            slot[3] = Width * .5f + pulse.X * PixelsPerMetre;
            slot[7] = Height * .5f + pulse.Z * PixelsPerMetre;
            slot[8] = (float)age;
            slot[9] = pulse.Speed;
            slot[10] = pulse.Wave;
            slot[11] = pulse.Silt;
            ++n;
        }
        return n;
    }
}
