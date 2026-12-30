#if DEBUG
using Godot;
using Slipcrest.Audio;

namespace Slipcrest.Runtime;

public partial class EngineSound
{
    public static int LibraryCount() => AudioBank.Samples.Length;
    public static int SampleCount(int index) => AudioBank.Samples[index].Length;
    public static AudioStreamWav Source(int kind, int band) => AudioBank.Wave((Clip)(kind * 8 + band));
    public int ActiveVoices() => _mix.Active;
    public double Level(string name) => _mix.Inspect(Enum.Parse<Clip>(name, true), false);
    public double BandLevel(int index) => _mix.Inspect(Bank(index), false);
    public double BandRate(int index) => _mix.Inspect(Bank(index), true);

    // Exercise wraparound with three blocks and two blocks of history.
    public AudioStreamPlayer ReplaySample()
    {
        _history = new short[4 * RideMixer.Block];
        for (int i = 0; i < 3; i++)
        {
            _mix.Render(RideMixer.Block);
            Remember();
        }
        Replay(.02, .5, true);
        return _replay!;
    }

    public void PauseSample() => Replay(.02, .5, false);

    public long Allocated(Machine m)
    {
        long bytes = GC.GetAllocatedBytesForCurrentThread();
        for (int i = 0; i < 60; i++)
        {
            Update(m, 1d / 60, true, 1, false);
            _mix.Render(RideMixer.Block);
        }
        return GC.GetAllocatedBytesForCurrentThread() - bytes;
    }

    // Advance the production mixer off-line, without waiting for a sound card.
    public Vector2[] Render(Machine m, int frames, bool world)
    {
        double dt = (double)frames / AudioBank.Rate;
        if (world)
        {
            _volume = 1;
            _mix.Begin();
            Ambience(m, dt, false);
        }
        else Update(m, dt, true, 1, false);
        var result = new Vector2[frames];
        for (int start = 0; start < frames; start += RideMixer.Block)
        {
            int count = Math.Min(frames - start, RideMixer.Block);
            _mix.Render(count);
            foreach (var buffer in _mix.Output)
                for (int i = 0; i < count; i++) result[start + i] += buffer[i];
        }
        return result;
    }
}
#endif
