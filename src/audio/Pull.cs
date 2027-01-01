namespace Slipcrest.Audio;

/// <summary>Recorded pulls through the rev range, cut into engine cycles by
/// tools/bake_engines.py. The low bits of the samples mark where the cycles
/// and the takes start. The takes follow each other up the range.</summary>
internal sealed class Pull
{
    // Beats are the strongest pulses of the exhaust. On a flat four or a V8 it
    // takes several until the sound repeats, since no two cylinders sound alike.
    // The big single of the ATV beats with every turn and fires on every other.
    private static readonly int[] Beats = [1, 2, 4, 2, 2, 4];
    // The cycles of a take that join up with the one after them, ordered by pitch.
    private readonly record struct Take(int[] Order, double[] Pitch)
    {
        internal double Low => Pitch[Pitch.Length / 25];
        internal double High => Pitch[^(1 + Pitch.Length / 25)];
    }

    internal readonly float[] Samples;
    internal readonly int[] Start, Length;
    private readonly Take[] _takes;

    internal Pull(ReadOnlySpan<short> raw, float[] samples)
    {
        Samples = samples;
        List<int> marks = [], first = [];
        for (int i = 0; i < raw.Length; i++)
        {
            if ((raw[i] & 3) == 3) first.Add(marks.Count);
            else if ((raw[i] & 3) != 0) marks.Add(i);
        }
        Start = marks.ToArray();
        Length = new int[Start.Length];
        for (int i = 0; i + 1 < Start.Length; i++)
            if ((raw[Start[i]] & 3) == 1) Length[i] = Start[i + 1] - Start[i];
        first.Add(Start.Length);
        _takes = new Take[first.Count - 1];
        for (int t = 0; t < _takes.Length; t++)
        {
            int[] order = Enumerable.Range(first[t], first[t + 1] - first[t]).Where(i => Length[i] > 0).OrderByDescending(i => Length[i]).ToArray();
            _takes[t] = new(order, Array.ConvertAll(order, i => Math.Log((double)AudioBank.Rate / Length[i])));
        }
    }

    internal static int BeatsPerCycle(int kind) => Beats[kind];

    /// <summary>The lower of the two takes around this pitch and how far the sound has
    /// moved on to the next, so one recording grows into the other over a third of an octave.</summary>
    internal (int Take, double Next) At(double rate)
    {
        double pitch = Math.Log(rate);
        for (int t = 0; t + 1 < _takes.Length; t++)
        {
            double u = Math.Clamp((pitch - .5 * (_takes[t].High + _takes[t + 1].Low)) / .26 + .5, 0, 1);
            if (u < 1) return (t, u * u * (3 - 2 * u));
        }
        return (_takes.Length - 1, 0);
    }

    /// <summary>A cycle of the take whose own pitch lies as close as any to this many
    /// cycles a second, a different one each time.</summary>
    internal int Pick(int take, double rate, int current, Random random)
    {
        var (order, pitches) = _takes[take];
        double pitch = Math.Log(rate);
        int at = Array.BinarySearch(pitches, pitch);
        if (at < 0) at = Math.Min(~at, pitches.Length - 1);
        if (at > 0 && pitch - pitches[at - 1] < Math.Abs(pitches[at] - pitch)) at--;
        double reach = Math.Abs(pitches[at] - pitch) + .03;
        int low = at, high = at;
        while (low > 0 && Math.Abs(pitches[low - 1] - pitch) < reach) low--;
        while (high + 1 < pitches.Length && Math.Abs(pitches[high + 1] - pitch) < reach) high++;
        int pick = order[random.Next(low, high + 1)];
        return Math.Abs(pick - current) > 3 ? pick : order[random.Next(low, high + 1)];
    }
}

/// <summary>Plays the cycles of a pull one after another at the revs of the engine.
/// It runs on through the recording while that keeps the pitch and otherwise moves to
/// a cycle nearby that does, so nothing repeats and the sound never leaps. Between two
/// takes it plays both, beat on beat.</summary>
internal sealed class EngineVoice
{
    private struct Cycle
    {
        internal int Mark;
        internal double Ahead, Half, Rate, Share, Level;
        internal bool Live;
    }

    // Takes next to each other in the range play on different lanes.
    private struct Lane
    {
        internal Cycle Next;
        internal int Take, Run;
        internal double Reach;
    }

    private readonly Cycle[] _cycles = new Cycle[12];
    private readonly Lane[] _lanes = new Lane[2];
    private readonly Random _random = new();
    private double _beat, _gasNow, _ahead;
    private bool _queued;
    private float _low;
    private Godot.Vector2 _gain;
    internal Godot.Vector2 Gain;
    internal double Beat, Gas;
    internal Pull? Pull;
    internal int Kind;

    internal void Clear()
    {
        Array.Clear(_cycles);
        Array.Clear(_lanes);
        _queued = false;
        _gain = Gain = default;
        _beat = _ahead = 0;
    }

    private void Queue(double spacing)
    {
        double target = AudioBank.Rate / spacing;
        var (take, next) = Pull!.At(target);
        Queue(ref _lanes[take & 1], take, target, 1 - next);
        Queue(ref _lanes[~take & 1], take + 1, target, next);
        _ahead = Math.Max(0, _ahead) + spacing;
        _queued = true;
    }

    // Close to its own revs a cycle is simply played faster or slower. Further
    // off the pipe would change size with the revs, so there the pulses move
    // apart or together and keep their sound.
    private void Queue(ref Lane lane, int take, double target, double share)
    {
        if (share <= 0)
        {
            lane.Next = default;
            return;
        }
        var pull = Pull!;
        int mark = lane.Next.Mark + 1;
        bool follows = lane.Next.Half > 0 && lane.Take == take && pull.Length[mark] > 0 && ++lane.Run < 60
            && Math.Abs(Math.Log(target * pull.Length[mark] / AudioBank.Rate)) < lane.Reach;
        if (!follows)
        {
            mark = pull.Pick(take, target, lane.Next.Mark, _random);
            lane.Run = 0;
        }
        double ratio = target * pull.Length[mark] / AudioBank.Rate;
        // At revs nobody recorded, run on through the closest there is.
        if (!follows) lane.Reach = Math.Max(.07, Math.Abs(Math.Log(ratio)) + .05);
        bool single = Pull.BeatsPerCycle(Kind) == 1;
        double rate = Math.Clamp(ratio, single ? .8 : .62, single ? 1.25 : 1.5);
        lane.Take = take;
        lane.Next = new Cycle { Mark = mark, Half = pull.Length[mark] / rate, Rate = rate, Share = share, Level = Math.Pow(share, .75) };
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
            if (!_queued) Queue(spacing);
            if (_ahead <= Math.Max(_lanes[0].Next.Half, _lanes[1].Next.Half))
            {
                foreach (ref var lane in _lanes.AsSpan())
                {
                    int slot = lane.Next.Half > 0 ? Array.FindIndex(_cycles, c => !c.Live) : -1;
                    if (slot >= 0) _cycles[slot] = lane.Next with { Live = true, Ahead = _ahead };
                }
                Queue(spacing);
            }
            double sum = 0, weight = 0;
            foreach (ref var c in _cycles.AsSpan())
            {
                if (!c.Live) continue;
                double u = c.Ahead / c.Half, w = 1 - u * u;
                w = u < 1 ? Math.Max(0, w * w) : 0;
                double cursor = Pull.Start[c.Mark] - c.Ahead * c.Rate;
                int at = (int)cursor;
                if (w > 0 && at >= 0 && at + 1 < samples.Length)
                    sum += w * c.Level * (samples[at] + (samples[at + 1] - samples[at]) * (cursor - at));
                weight += w * c.Share;
                if (--c.Ahead < -c.Half) c.Live = false;
            }
            _ahead--;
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
