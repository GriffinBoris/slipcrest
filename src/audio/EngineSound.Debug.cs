#if DEBUG
using Godot;
using Slipcrest.Audio;

namespace Slipcrest.Runtime;

public partial class EngineSound
{
    public static int LibraryCount() => AudioBank.Samples.Length;
    public static int SampleCount(int index) => AudioBank.Direct((Clip)index)
        ? AudioBank.Wave((Clip)index).Data.Length / sizeof(short) : AudioBank.Samples[index].Length;
    public static AudioStreamWav Source(int kind, int band) => AudioBank.Wave((Clip)(kind * 3 + band));
    public int ActiveVoices() => _mix.Active;
    public double Level(string name) => _mix.Inspect(Enum.Parse<Clip>(name, true), false);
    public double Idle() => _mix.Inspect(Idling, false);
    public double Start() => _mix.Inspect(Starter, false);
    public double Pulling() => _mix.Motor.Gain.Length() / 1.41421356;
    public double Beat() => _mix.Motor.Beat;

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

    // How much is still heard a tenth of a second after the engine has cut out.
    public double Rings(Machine m)
    {
        double Power(int blocks)
        {
            double sum = 0;
            for (int k = 0; k < blocks; k++)
            {
                _mix.Render(RideMixer.Block);
                foreach (var v in _mix.Output[0]) sum += v.LengthSquared();
            }
            return Math.Sqrt(sum / blocks);
        }
        Update(m, .1, true, 1, false);
        Power(80);
        double loud = Power(20);
        _mix.Begin();
        Power(9);
        return Power(9) / loud;
    }

    // Advance the production mixer off-line, without waiting for a sound card.
    public Vector2[] Render(Machine m, int frames, bool world)
    {
        double dt = (double)frames / AudioBank.Rate;
        if (world)
        {
            _volume = 1;
            _mix.Begin();
            Ambience(m, dt);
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
