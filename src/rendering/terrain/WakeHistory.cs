using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Rendering.Terrain;

/// <summary>What the water looks like where something pushes it. The work of the
/// push goes three ways: into waves that run out to both sides, into bubbles and
/// into sheets thrown clear of the surface. Heights in metres, throws in metres a
/// second, Foam, Fan and Jet from 0 for clear water to 1 for white. Lean says how
/// much more of it goes to the left (1) or to the right (-1).</summary>
internal readonly record struct Splash(float Wave, float Hole, float Foam, float Fan, float Out, float Up,
    float Jet, float Back, float Rise, float Lean)
{
    internal static Splash From(in Stir stir)
    {
        if (stir.Draft <= 0) return default;
        double speed = stir.Speed, pace = Max(speed, Abs(stir.Slip) * Min(1, stir.Thrown / 200));
        double push = stir.Heap + .6 * Abs(stir.Aside);
        // Two crests carry this work off at 1/8 ρgH² for each metre of their width.
        // The faster the machine, the more of it goes up as spray instead.
        double work = push * .3 / (1 + speed * speed / 400);
        double wave = Sqrt(4 * work / (WheelImmersion.Density * VehicleDynamics.Gravity * (.7 + 1.5 * stir.Girth)));
        wave = Min(wave, .04 + .85 * stir.Draft) * Smooth(.2, 2.4, speed);
        // Water needs a moment to close behind whatever cut through it.
        double hole = .8 * Min(stir.Draft, .4) * Smooth(1, 7, speed);
        double foam = 1 - Exp(-(push + .7 * stir.Thrown) / (900 * stir.Girth + 60));
        // A deep tire meets the water steeply and throws it up. One that skims
        // throws a flat sheet far to both sides.
        double steep = Min(1, stir.Draft / .35);
        double sheet = speed < .5 ? 0 : 1 - Exp(-push / (7 * speed * speed * stir.Girth + 25 * speed + 60));
        double up = Min(7.5, .9 + speed * (.075 + .19 * steep));
        // Lugs that outrun the water kick it back and up.
        double jet = 1 - Exp(-stir.Thrown / (26 * Max(1, speed) + 20 * stir.Slip * Sign(stir.Slip) + 40));
        return new((float)wave, (float)hole, (float)(foam * Smooth(1.5, 7, pace)),
            (float)(sheet * Smooth(2.5, 9, speed)), (float)(Min(9, .6 + speed * (.34 - .06 * steep))), (float)up,
            (float)(jet * Smooth(1.5, 6, stir.Slip)), (float)(.4 * Max(0, stir.Slip)), (float)Min(10, 1.6 + .55 * Max(0, stir.Slip)),
            (float)(-stir.Aside / (stir.Heap + Abs(stir.Aside) + 1)));
    }

    /// <summary>How a drop leaves the tire, as in splash.gdshader. Side runs from
    /// -1 to 1 across the tread and lip from the foot of a sheet to its edge.</summary>
    internal Vector3 Fling(Vector3 motion, bool jet, float side, float lip)
    {
        motion.Y = 0;
        float speed = motion.Length();
        var on = speed > .05f ? motion / speed : Vector3.Back;
        var left = Vector3.Up.Cross(on);
        if (jet) return on * (.12f * speed - Back) + left * (side * (.5f + .07f * Rise)) + Vector3.Up * (Rise * (1 - .32f * side * side) * (.6f + .4f * lip));
        float hand = Sign(side), lean = hand * Lean;
        return motion * .2f + left * (hand * Out * (1.05f - .35f * lip) * (1 + .8f * lean)) + Vector3.Up * (Up * (.1f + .9f * lip) * (1 + .5f * lean));
    }
}

/// <summary>The path of every tire and frame through the water. Surface and spray
/// are drawn from it in closed form, so they can be seen again at any time of a
/// replay. Nothing here feeds forces or mass back to the ride.</summary>
internal sealed class WakeHistory
{
    internal const int Rate = 30, Seconds = 12, Riders = 10, Slots = Riders * VehicleDynamics.Stirrers;
    // Old water changes slowly. Past these ages one stroke covers two samples, then four.
    private const int Fresh = 44, Settled = 124;
    // The newest marks come first, so only the oldest foam of a crowd is lost.
    internal const int Batch = 3600, Sheets = Slots * (int)(Flight * Rate + 2);
    internal const int Stride = 16, SheetStride = 20;
    internal const double Flight = 1.15;
    // Keep the entire instant replay, including the approach to its first frame.
    private const int Frames = Rate * (Seconds + 12) + 2;

    private record struct Mark(Vector3 At, Vector2 Motion, Vector2 Flow, Splash Splash, float Pace, float Silt, float Girth);
    private readonly Mark[] _marks = new Mark[Frames * Slots];
    private readonly double[] _times = new double[Frames];
    // One past the last slot in use, so dry and empty water costs nothing.
    private readonly int[] _wet = new int[Frames];
    private long _frame = -1;
    private int _stored;
    internal int Count { get; private set; }

    internal void Clear()
    {
        _frame = -1;
        _stored = Count = 0;
    }

    /// <summary>Opens the next frame if one is due.</summary>
    internal bool Due(double time)
    {
        if (_stored > 0)
        {
            double since = time - _times[_frame % Frames];
            if (since < 0) Clear();
            else if (since < 1d / Rate - 1e-6) return false;
        }
        int row = (int)(++_frame % Frames);
        _times[row] = time;
        _wet[row] = 0;
        Array.Clear(_marks, row * Slots, Slots);
        _stored = Min(_stored + 1, Frames);
        return true;
    }

    // How fast waves of this length run.
    internal static double Celerity(double depth, double length)
    {
        double k = Tau / length;
        return Sqrt(VehicleDynamics.Gravity * Tanh(k * Max(0, depth)) / k);
    }

    internal void Sample(VehicleDynamics body, SandSimulation sand, int rider)
    {
        if (rider >= Riders) return;
        Span<Stir> stirs = stackalloc Stir[VehicleDynamics.Stirrers];
        body.Stirs(sand, stirs);
        double share = body.Mass * VehicleDynamics.Gravity / body.Wheels.Length;
        int row = (int)(_frame % Frames);
        for (int i = 0; i < stirs.Length; i++)
        {
            ref readonly var stir = ref stirs[i];
            if (stir.Draft <= 0) continue;
            int slot = rider * VehicleDynamics.Stirrers + i;
            // A wave takes a moment to heap up. Spray jumps with every hop, but no
            // sheet of it begins in full width.
            var splash = Splash.From(stir);
            var was = Has(_frame - 1, slot) ? At(_frame - 1, slot).Splash : default;
            splash = splash with
            {
                Wave = float.Lerp(was.Wave, splash.Wave, .3f), Hole = float.Lerp(was.Hole, splash.Hole, .5f),
                Fan = float.Lerp(was.Fan, splash.Fan, .6f), Jet = float.Lerp(was.Jet, splash.Jet, .6f)
            };
            double speed = stir.Speed, silt = 0;
            if (i < body.Wheels.Length && body.Wheels[i] is { contact: true } tire)
            {
                // Only a tire that touches the bed clouds the water.
                double load = Clamp(tire.force / share, 0, 1.5);
                silt = Clamp(tire.width / .28, .38, 1.6) * Clamp(Max(speed, .33 * Abs(tire.speed * tire.radius)) / 20, 0, 1.8) *
                    Smooth(.002, .075, stir.Depth) * (.24 + .76 * Smooth(.1, 1.2, load)) *
                    (.25 + .75 * Smooth(.5, 10, tire.slip)) * (.4 + .6 * tire.loose);
            }
            if (!(splash.Wave + splash.Foam + splash.Jet + silt > .002)) continue;
            // Waves cannot outrun what makes them. Behind a slow machine they open
            // a wide V, behind a fast one a narrow one.
            double pace = Min(.36 * speed, Celerity(stir.Depth, 3 + 4 * stir.Girth));
            var motion = new Vector2(stir.Motion.X, stir.Motion.Z);
            _marks[row * Slots + slot] = new(stir.At, motion, stir.Flow, splash, (float)pace, (float)silt, (float)stir.Girth);
            _wet[row] = slot + 1;
            Count = Min(Count + 1, _marks.Length);
        }
    }

    // Two values between 0 and top in one float, exact to 1/4095 of top.
    private static float Pack(float a, float b, float top)
    {
        static float Unit(float x) => MathF.Round(Math.Clamp(x, 0, 1) * 4095);
        return Unit(a / top) * 4096 + Unit(b / top);
    }

    private static float Heading(Vector2 v) => v.LengthSquared() < .0004f ? .5f : .5f + v.Angle() / (2.0002f * Mathf.Pi);

    private ref readonly Mark At(long frame, int slot) => ref _marks[frame % Frames * Slots + slot];

    private bool Has(long frame, int slot) => frame >= 0 && frame > _frame - _stored && At(frame, slot).Girth > 0;

    private static Vector3 Flat(Vector2 v) => new(v.X, 0, v.Y);

    // Where the current has carried a mark by now.
    private static Vector2 Adrift(in Mark mark, double age) =>
        new(mark.At.X + mark.Flow.X * (float)age, mark.At.Z + mark.Flow.Y * (float)age);

    // One stroke runs from an older mark to the next on the same path. The last one
    // ends at the machine. A path begins and ends in clear water.
    private void Stroke(long frame, int step, int slot, long newest, double time, out Mark old, out Mark next, out double start, out double end)
    {
        old = At(frame, slot);
        start = time - _times[frame % Frames];
        end = 0;
        double ahead = Min(start, 1d / Rate);
        if (frame < newest)
        {
            end = time - _times[(frame + step) % Frames];
            ref readonly var after = ref At(frame + step, slot);
            // A machine that was moved leaves no line across the water.
            bool on = after.Girth > 0 && after.At.DistanceSquaredTo(old.At) < 9 * step * step;
            next = on ? after : old with { Splash = default, Silt = 0 };
            ahead = on ? 0 : start - end;
        }
        else next = old;
        next.At += Flat((old.Motion + old.Flow) * (float)ahead);
        if (!Has(frame - step, slot)) old = old with { Splash = default, Silt = 0 };
    }

    // Each instance has six numbers for the place, then eight for the profile. See
    // wake_field.gdshader.
    internal int Write(double time, Span<float> target, Vector2 center, int pixels, float pitch)
    {
        int n = 0, step = 1;
        float half = pixels * .5f;
        long newest = Newest(time), fresh = (newest - Fresh) & ~3L, settled = (newest - Settled) & ~3L;
        for (long frame = newest; frame >= 0 && frame > _frame - _stored && time - _times[frame % Frames] < Seconds; frame -= step)
        {
            for (int slot = 0, last = _wet[frame % Frames]; slot < last && n < Batch - 1; ++slot)
            {
                ref readonly var mark = ref At(frame, slot);
                if (mark.Girth <= 0) continue;
                // Look at the place before the rest. Most old water is out of view.
                double start = time - _times[frame % Frames];
                var p = (Adrift(mark, start) - center) * pitch;
                float reach = half + pitch * (3 + 3 * mark.Girth + 4 * mark.Pace) + pitch * 3 * step;
                if (Abs(p.X) > reach || Abs(p.Y) > reach) continue;
                Stroke(frame, step, slot, newest, time, out var a, out var b, out _, out double end);
                if (start > 5.5 && a.Splash.Foam + b.Splash.Foam < .01f) continue;
                var q = (Adrift(b, end) - center) * pitch;
                Put(target, n++, a, b, start, end, p, q, half);
                if (frame < newest) continue;
                // The heap ahead of the tire.
                var on = b.Motion.LengthSquared() > .01f ? b.Motion.Normalized() : Vector2.Down;
                Put(target, n++, b, b with { Splash = default, Silt = 0 }, 0, -1, q, q + on * pitch * (.35f + 1.1f * b.Girth), half);
            }
            if (frame == fresh) step = 2;
            if (frame == settled) step = 4;
        }
        return n;
    }

    private static void Put(Span<float> target, int n, in Mark a, in Mark b, double start, double end, Vector2 p, Vector2 q, float half)
    {
        var slot = target.Slice(n * Stride, Stride);
        slot[0] = p.X + half;
        slot[1] = q.X + half;
        slot[2] = slot[6] = 0;
        slot[3] = (float)start;
        slot[4] = p.Y + half;
        slot[5] = q.Y + half;
        slot[7] = (float)end;
        slot[8] = Pack(a.Splash.Wave, b.Splash.Wave, 1);
        slot[9] = Pack(a.Splash.Hole, b.Splash.Hole, 1);
        slot[10] = Pack(a.Splash.Foam, b.Splash.Foam, 1);
        slot[11] = Pack(a.Silt, b.Silt, 4);
        slot[12] = Pack(Heading(a.Motion), Heading(b.Motion), 1);
        slot[13] = Pack(a.Pace, b.Pace, 4);
        slot[14] = a.Girth;
        slot[15] = 0;
    }

    // Sheets in flight, as strokes in space. See splash.gdshader.
    internal int Throw(double time, Span<float> target)
    {
        int n = 0;
        long newest = Newest(time);
        for (long frame = newest; frame >= 0 && frame > _frame - _stored; --frame)
        {
            int row = (int)(frame % Frames);
            if (time - _times[row] >= Flight) break;
            for (int slot = 0; slot < _wet[row] && n < Sheets; ++slot)
            {
                if (At(frame, slot).Girth <= 0) continue;
                Stroke(frame, 1, slot, newest, time, out var a, out var b, out double start, out double end);
                var (s, t) = (a.Splash, b.Splash);
                if (Max(Max(s.Fan, t.Fan), Max(s.Jet, t.Jet)) < .02f) continue;
                var data = target.Slice(n * SheetStride, SheetStride);
                (data[0], data[1], data[2], data[3]) = (a.At.X, a.At.Y, a.At.Z, (float)start);
                (data[4], data[5], data[6], data[7]) = (b.At.X, b.At.Y, b.At.Z, (float)end);
                (data[8], data[9], data[10], data[11]) = (a.Motion.X, a.Motion.Y, b.Motion.X, b.Motion.Y);
                data[12] = Pack(s.Out, t.Out, 16);
                data[13] = Pack(s.Up, t.Up, 16);
                data[14] = Pack(s.Fan, t.Fan, 1);
                data[15] = Pack(.5f + .5f * s.Lean, .5f + .5f * t.Lean, 1);
                data[16] = Pack(s.Back, t.Back, 32);
                data[17] = Pack(s.Rise, t.Rise, 16);
                data[18] = Pack(s.Jet, t.Jet, 1);
                data[19] = a.Girth + 8 * (frame % 512) + (slot % VehicleDynamics.Stirrers) * 4096;
                ++n;
            }
        }
        return n;
    }

    private long Newest(double time)
    {
        long frame = _frame;
        while (frame > _frame - _stored && _times[frame % Frames] > time) --frame;
        return frame > _frame - _stored ? frame : -1;
    }
}
