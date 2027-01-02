using Godot;
using static System.Math;

namespace Slipcrest.Audio;

internal enum Bus { Engine, Ground, Body, World, Interface }

// Audio runs on the presentation side only. One stereo buffer per bus lets
// the renderer interpolate pitch and pan as well as gain between updates.
internal sealed class RideMixer
{
    internal const int Block = 512;
    internal const int Limit = 24;
    internal readonly Vector2[][] Output = [new Vector2[Block], new Vector2[Block], new Vector2[Block], new Vector2[Block]];
    private readonly Random _random = new();
    private readonly Voice[] _voices = new Voice[Limit];
    private readonly Vector2[] _delay = new Vector2[5513];
    private int _write;
    private Vector2 _low, _outside;
    private float _echo, _damping, _duck = 1, _closed;
    private readonly Hall _hall = new();
    internal readonly EngineVoice Motor = new(), Chest = new();
    // Roofed is 1 in a tunnel and 0 under the sky.
    internal double Canyon, Woods, Roofed, Pan;
    internal int Collector;
    internal int Capacity = Limit;
    internal double Between(double min, double max) => min + _random.NextDouble() * (max - min);

    private struct Voice
    {
        internal Clip Clip;
        internal Bus Bus;
        internal bool Live, Loop;
        internal double Cursor, Rate, TargetRate;
        internal int End, Restart, Overlap;
        internal Vector2 Gain, Target;
    }

    internal void Begin()
    {
        foreach (ref var v in _voices.AsSpan())
            if (v.Loop) v.Target = default;
        Motor.Gain = Chest.Gain = default;
    }

    internal void Clear()
    {
        Array.Clear(_voices);
        Array.Clear(_delay);
        Motor.Clear();
        Chest.Clear();
        _hall.Clear();
        _low = _outside = default;
    }

    private Vector2 Place(double gain, double pan)
    {
        float side = (float)Clamp(Pan + pan, -.94, .94);
        return new Vector2(MathF.Sqrt(1 - side), MathF.Sqrt(1 + side)) * (float)gain;
    }

    // Chest is the share of a second, dull voice an octave below the first.
    internal void Drive(int kind, double beat, double gas, double gain, double pan, double chest)
    {
        (Motor.Kind, Motor.Pull, Motor.Beat, Motor.Gas) = (kind, AudioBank.Pulls[kind], beat, gas);
        (Chest.Kind, Chest.Pull, Chest.Beat, Chest.Gas) = (kind, AudioBank.Pulls[kind], beat * .5, 0);
        Motor.Gain = Place(gain, pan);
        Chest.Gain = Place(gain * chest, pan);
    }

    internal void Play(Clip clip, Bus bus, double gain, double rate = 1, double pan = 0, bool loop = false, double from = 0)
    {
        if (gain < .001) return;
        int slot = -1;
        for (int i = 0; i < Capacity; i++)
        {
            ref var voice = ref _voices[i];
            if (!voice.Live)
            {
                if (slot < 0) slot = i;
                continue;
            }
            if (loop && voice.Loop && voice.Clip == clip)
            {
                slot = i;
                break;
            }
        }
        // Teleports and rapid scrubbing can change all the beds before the
        // next audio callback. Recycle a silent tail before dropping a cue.
        if (slot < 0)
        {
            for (int i = 0; i < Capacity; i++)
            {
                ref var tail = ref _voices[i];
                if (tail.Loop && tail.Target == default && tail.Gain.LengthSquared() < .0002f)
                {
                    tail.Live = false;
                    slot = i;
                    break;
                }
            }
            if (slot < 0) return;
        }
        ref var v = ref _voices[slot];
        if (!v.Live)
        {
            v = new Voice { Live = true, Clip = clip, Bus = bus, Loop = loop, Rate = rate, Cursor = from * AudioBank.Rate };
            if (loop)
            {
                int n = AudioBank.Samples[(int)clip].Length;
                v.Cursor = _random.Next(n / 2);
                Splice(ref v, n);
            }
        }
        v.Target = Place(gain, pan);
        v.TargetRate = rate;
        // Whatever begins in the middle swells within a few blocks.
        if (!loop && from == 0) v.Gain = v.Target;
    }

    // Both reads continue through the overlap. No discontinuity even at
    // fractional rates. Vary the loop length and landing point independently.
    private void Splice(ref Voice v, int size)
    {
        v.Overlap = Min(size / 8, v.Bus == Bus.World ? 23000 : 3300);
        v.End = size - 2 - _random.Next(size / 5);
        v.Restart = _random.Next(size / 4);
    }

    private static float Read(float[] samples, double cursor)
    {
        int i = (int)cursor;
        return samples[i] + (samples[i + 1] - samples[i]) * (float)(cursor - i);
    }

    private void Render(ref Voice v, int count)
    {
        var samples = AudioBank.Samples[(int)v.Clip];
        var buffer = Output[(int)v.Bus];
        double pitch = (v.TargetRate - v.Rate) * .38 / count;
        var gain = (v.Target - v.Gain) * ((v.Bus == Bus.World ? .055f : .32f) / count);
        for (int i = 0; i < count; i++)
        {
            float x = Read(samples, v.Cursor);
            if (v.Loop && v.Cursor >= v.End - v.Overlap)
            {
                double t = v.Cursor - v.End + v.Overlap;
                float weight = (float)(t / v.Overlap);
                x = x * MathF.Sqrt(1 - weight) + Read(samples, v.Restart + t) * MathF.Sqrt(weight);
            }
            v.Gain += gain;
            buffer[i] += v.Gain * x;
            v.Rate += pitch;
            v.Cursor += v.Rate;
            if (v.Loop && v.Cursor >= v.End)
            {
                v.Cursor += v.Restart + v.Overlap - v.End;
                Splice(ref v, samples.Length);
            }
            else if (!v.Loop && v.Cursor >= samples.Length - 1)
            {
                v.Live = false;
                return;
            }
        }
        if (v.Loop && v.Target == default && v.Gain.LengthSquared() < 1e-6) v.Live = false;
    }

    internal void Render(int count)
    {
        foreach (var buffer in Output) Array.Clear(buffer, 0, count);
        foreach (ref var voice in _voices.AsSpan())
            if (voice.Live) Render(ref voice, count);
        Motor.Render(Output[(int)Bus.Engine], count);
        Chest.Render(Output[(int)Bus.Engine], count);

        // A brief engine dip makes impacts and controls audible. Reflections
        // come back from the opposite side of the canyon about 125 ms later.
        var engine = Output[(int)Bus.Engine];
        var body = Output[(int)Bus.Body];
        var ground = Output[(int)Bus.Ground];
        for (int i = 0; i < count; i++)
        {
            var x = engine[i];
            _low += (x - _low) * .09f;
            _damping += ((float)Woods - _damping) * .0003f;
            _echo += ((float)Canyon - _echo) * .0003f;
            float colour = Collector == 1 ? .32f : Collector == 2 ? -.47f : 0;
            x += (x - _low) * (colour - .28f * _damping);
            float target = 1 - Min(.38f, 1.9f * (Abs(body[i].X) + Abs(body[i].Y)) + .48f * Abs(ground[i].X));
            _duck += (target - _duck) * (target < _duck ? .008f : .00018f);
            var reflection = _delay[_write];
            engine[i] = x * _duck + new Vector2(reflection.Y, reflection.X) * (.15f * _echo);
            _delay[_write] = x + body[i];
            if (++_write == _delay.Length) _write = 0;
        }
        if (Roofed == 0 && _closed < .001f) return;
        // Walls throw back what the machine gives, and shut out the world.
        var world = Output[(int)Bus.World];
        for (int i = 0; i < count; i++)
        {
            _closed += ((float)Roofed - _closed) * .0001f;
            engine[i] += _hall.Pass((engine[i] + body[i] + .5f * ground[i]) * _closed) * .48f;
            _outside += (world[i] - _outside) * .09f;
            world[i] += (.55f * _outside - world[i]) * _closed;
        }
    }

#if DEBUG
    internal int Active
    {
        get
        {
            int count = 0;
            foreach (var v in _voices) if (v.Live) count++;
            return count;
        }
    }
    internal double Inspect(Clip clip, bool pitch)
    {
        foreach (var v in _voices)
            if (v.Live && v.Clip == clip) return pitch ? v.TargetRate : v.Target.Length() / 1.41421356;
        return 0;
    }
#endif
}
