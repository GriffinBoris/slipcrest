namespace Slipcrest.Audio;

/// <summary>A recorded pull through the rev range, cut into engine cycles by
/// tools/bake_engines.py. The low bits of the samples mark where they start.</summary>
internal sealed class Pull
{
    // Beats are the strongest pulses of the exhaust. On a flat four or a V8 it
    // takes several until the sound repeats, since no two cylinders sound alike.
    private static readonly int[] Beats = [1, 1, 4, 2, 2, 4];
    internal readonly float[] Samples;
    internal readonly int[] Start, Length;
    // Cycles that join up with the one after them, ordered by pitch.
    private readonly int[] _order;
    private readonly double[] _pitch;

    internal Pull(ReadOnlySpan<short> raw)
    {
        Samples = new float[raw.Length];
        var marks = new List<int>();
        for (int i = 0; i < raw.Length; i++)
        {
            Samples[i] = raw[i] / 32768f;
            if ((raw[i] & 3) != 0) marks.Add(i);
        }
        Start = marks.ToArray();
        Length = new int[Start.Length];
        for (int i = 0; i + 1 < Start.Length; i++)
            if ((raw[Start[i]] & 3) == 1) Length[i] = Start[i + 1] - Start[i];
        _order = Enumerable.Range(0, Start.Length).Where(i => Length[i] > 0).OrderByDescending(i => Length[i]).ToArray();
        _pitch = Array.ConvertAll(_order, i => Math.Log((double)AudioBank.Rate / Length[i]));
    }

    internal static int BeatsPerCycle(int kind) => Beats[kind];

    /// <summary>A cycle whose own pitch lies as close as any to this many cycles a second,
    /// a different one each time.</summary>
    internal int Pick(double rate, int current, Random random)
    {
        double pitch = Math.Log(rate);
        int at = Array.BinarySearch(_pitch, pitch);
        if (at < 0) at = Math.Min(~at, _pitch.Length - 1);
        if (at > 0 && pitch - _pitch[at - 1] < Math.Abs(_pitch[at] - pitch)) at--;
        double reach = Math.Abs(_pitch[at] - pitch) + .03;
        int low = at, high = at;
        while (low > 0 && Math.Abs(_pitch[low - 1] - pitch) < reach) low--;
        while (high + 1 < _pitch.Length && Math.Abs(_pitch[high + 1] - pitch) < reach) high++;
        int pick = _order[random.Next(low, high + 1)];
        return Math.Abs(pick - current) > 3 ? pick : _order[random.Next(low, high + 1)];
    }
}

/// <summary>Plays the cycles of a pull one after another at the revs of the engine.
/// It runs on through the recording while that keeps the pitch and otherwise moves to
/// a cycle that does, so nothing repeats and no two unrelated beats overlap.</summary>
internal sealed class EngineVoice
{
    private struct Cycle
    {
        internal int Mark;
        internal double Ahead, Half, Rate;
        internal bool Live;
    }

    private readonly Cycle[] _cycles = new Cycle[6];
    private readonly Random _random = new();
    private Cycle _next;
    private int _run;
    private double _beat, _gasNow, _reach;
    private float _low;
    private Godot.Vector2 _gain;
    internal Godot.Vector2 Gain;
    internal double Beat, Gas;
    internal Pull? Pull;
    internal int Kind;

    internal void Clear()
    {
        Array.Clear(_cycles);
        _next = default;
        _gain = Gain = default;
        _beat = 0;
    }

    // Close to its own revs a cycle is simply played faster or slower. Further
    // off the pipe would change size with the revs, so there the pulses move
    // apart or together and keep their sound.
    private void Queue(double spacing)
    {
        var pull = Pull!;
        double target = AudioBank.Rate / spacing;
        int mark = _next.Mark + 1;
        bool follows = _next.Half > 0 && mark < pull.Length.Length && pull.Length[mark] > 0 && ++_run < 60
            && Math.Abs(Math.Log(target * pull.Length[mark] / AudioBank.Rate)) < _reach;
        if (!follows)
        {
            mark = pull.Pick(target, _next.Mark, _random);
            _run = 0;
        }
        double ratio = target * pull.Length[mark] / AudioBank.Rate;
        // At revs nobody recorded, run on through the closest there is.
        if (!follows) _reach = Math.Max(.07, Math.Abs(Math.Log(ratio)) + .05);
        bool single = Pull.BeatsPerCycle(Kind) == 1;
        double rate = Math.Clamp(ratio, single ? .8 : .62, single ? 1.25 : 1.5);
        _next = new Cycle { Mark = mark, Ahead = Math.Max(0, _next.Ahead) + spacing, Half = pull.Length[mark] / rate, Rate = rate };
    }

    internal void Render(Godot.Vector2[] buffer, int count)
    {
        if (Pull == null || Gain == default && _gain.LengthSquared() < 1e-7f) return;
        if (_beat <= 0) (_beat, _gasNow) = (Beat, Gas);
        double step = (Beat - _beat) / count, press = (Gas - _gasNow) / count;
        var fade = (Gain - _gain) * (.4f / count);
        int beats = Pull.BeatsPerCycle(Kind);
        float[] samples = Pull.Samples;
        for (int i = 0; i < count; i++)
        {
            _beat += step;
            double spacing = beats * AudioBank.Rate / Math.Max(8, _beat);
            if (_next.Half <= 0) Queue(spacing);
            if (_next.Ahead <= _next.Half)
            {
                int slot = Array.FindIndex(_cycles, c => !c.Live);
                if (slot >= 0) _cycles[slot] = _next with { Live = true };
                Queue(spacing);
            }
            double sum = 0, weight = 0;
            foreach (ref var c in _cycles.AsSpan())
            {
                if (!c.Live) continue;
                double u = c.Ahead / c.Half, w = 1 - u * u;
                w = Math.Max(0, w * w);
                double cursor = Pull.Start[c.Mark] - c.Ahead * c.Rate;
                int at = (int)cursor;
                if (at >= 0 && at + 1 < samples.Length && u is > -1 and < 1)
                    sum += w * (samples[at] + (samples[at + 1] - samples[at]) * (cursor - at));
                weight += w;
                if (--c.Ahead < -c.Half) c.Live = false;
            }
            _next.Ahead--;
            float x = (float)(sum / Math.Max(1, weight));
            // A shut throttle takes the bark out of the pipe.
            _low += (x - _low) * .12f;
            _gasNow += press;
            x = _low * 1.15f + (x - _low * 1.15f) * (float)_gasNow;
            _gain += fade;
            buffer[i] += _gain * x;
        }
    }
}
