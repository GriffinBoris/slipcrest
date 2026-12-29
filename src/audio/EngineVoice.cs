using Godot;
using System.Runtime.InteropServices;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Audio;

/// <summary>
/// The same mono recordings feed all listeners. Only the independent splice
/// cursors and random sequence belong to an individual voice.
/// </summary>
public partial class EngineVoice : RefCounted
{
    private static readonly Dictionary<(ulong Id, int Exhaust), float[]> Banks = [];
    private readonly RandomNumberGenerator _random = new();
    private float[] _source = [];
    private Vector2[] _weights = [];
    private static readonly Dictionary<int, Vector2[]> Fades = [];
    [ThreadStatic] private static Vector2[]? _block;
    private int _maximum;
    public int Period { get; private set; }
    public int Overlap => _weights.Length;
    public int Last { get; private set; } = -1;
    public int Tail { get; private set; } = -1;
    public int Joins { get; private set; }

    private static float[] Samples(AudioStreamWav wav, int exhaust)
    {
        var key = (wav.GetInstanceId(), exhaust);
        if (Banks.TryGetValue(key, out var samples)) return samples;
        if (wav.Format != AudioStreamWav.FormatEnum.Format16Bits || wav.Stereo)
            throw new InvalidDataException("Expected mono PCM16 engine bank");
        if (exhaust == 0)
        {
            var raw = MemoryMarshal.Cast<byte, short>(wav.Data.AsSpan());
            samples = new float[raw.Length];
            for (int i = 0; i < samples.Length; ++i) samples[i] = raw[i] / 32768f;
        }
        else
        {
            var dry = Samples(wav, 0);
            samples = new float[dry.Length];
            bool sport = exhaust == 1;
            int delay = sport ? 38 : 172;
            double low = 0;
            for (int i = -200; i < dry.Length; ++i)
            {
                double x = dry[i < 0 ? i + dry.Length : i];
                low += .04389 * (x - low);
                if (i < 0) continue;
                double echo = dry[i < delay ? i - delay + dry.Length : i - delay];
                double level = sport ? 2.27 * x - 1.46 * low - .22 * echo : .57 * x + 1.08 * low + .22 * echo;
                samples[i] = (float)Tanh(level);
            }
        }
        return Banks[key] = samples;
    }

    public static void Warm(AudioStreamWav wav, int exhaust) => Samples(wav, exhaust);

    public static Vector2[] Inspect(AudioStreamWav wav, int exhaust) =>
        Array.ConvertAll(Samples(wav, exhaust), x => new Vector2(x, x));

    public void Configure(AudioStreamWav wav, int cycle, long seed, int exhaust)
    {
        _source = Samples(wav, exhaust);
        _random.Seed = (ulong)seed;
        Period = Max(cycle, 1);
        _maximum = (int)Floor(wav.MixRate * .32 / Period) * Period;
        _weights = Weights(cycle);
    }

    private static Vector2[] Weights(int cycle)
    {
        if (Fades.TryGetValue(cycle, out var known)) return known;
        var weights = new Vector2[cycle > 0 ? cycle * 2 : 1232];
        for (int i = 0; i < weights.Length; ++i)
        {
            double f = Smooth(0, weights.Length - 1, i);
            var pair = new Vector2((float)(1 - f), (float)f);
            weights[i] = cycle > 0 ? pair.Lerp(pair.Normalized(), .72f) : pair.Normalized();
        }
        return Fades[cycle] = weights;
    }

    // Each block contains a whole number of firings. Blend only the overlap
    // to avoid repeating a short loop at constant RPM.
    // The generated audio stream copies these samples during PushBuffer.
    // Results remain valid until the next refill on this thread. PushBuffer
    // copies them before another voice starts, so only one block is needed.
    internal ReadOnlySpan<Vector2> NextBlock()
    {
        int count = _random.RandiRange((_maximum / Period + 1) / 2, _maximum / Period) * Period;
        int stop = (_source.Length - count - Overlap) / Period;
        int start = _random.RandiRange(0, stop) * Period;
        if (Last >= 0 && Abs(Last - start) < _maximum)
            start = (start + stop / 2 * Period) % ((stop + 1) * Period);
        if (_block == null || _block.Length < _maximum) _block = new Vector2[_maximum];
        var block = _block.AsSpan(0, count);
        for (int i = 0; i < count; ++i)
        {
            float x = _source[start + i];
            if (Tail >= 0 && i < Overlap)
                x = _source[Tail + i] * _weights[i].X + x * _weights[i].Y;
            block[i] = new(x, x);
        }
        if (Tail >= 0) ++Joins;
        Last = start;
        Tail = start + count;
        return block;
    }

#if DEBUG
    // Script tests keep independent copies for sample comparison.
    public Vector2[] Next() => NextBlock().ToArray();
#endif
    public int Maximum => _maximum;
}
