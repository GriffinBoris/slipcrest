using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;

namespace Slipcrest.Runtime;

public partial class EngineSound
{
    private static readonly Lazy<AudioStreamWav> Foam = new(BuildFoam);
    private AudioStreamPlayer? _water;

    // Band-limited rush with irregular droplet bursts and short resonances.
    // Shared mono PCM. Build once on approach, before any wheel touches water.
    private static AudioStreamWav BuildFoam()
    {
        const int rate = 24000, frames = rate * 7, overlap = 1800;
        var rng = new Random(9293);
        var samples = new float[frames + overlap];
        double low = 0, body = 0, high = 0, burst = 0, bubble = 0, last = 0, tone = 0;
        for (int i = 0; i < samples.Length; i++)
        {
            double x = 2 * rng.NextDouble() - 1;
            low += .019 * (x - low);
            body += .18 * (x - body);
            high += .78 * (x - high);
            if (rng.NextDouble() < .005)
            {
                burst = rng.NextDouble();
                tone = 1.95 * Cos(.18 + 1.4 * rng.NextDouble());
            }
            double v = tone * bubble - .953 * last + (2*rng.NextDouble()-1)*.018*burst;
            last = bubble;
            bubble = v;
            burst *= .996;
            samples[i] = (float)(.48*(body-low) + (.12+.45*burst)*(high-body) + bubble);
        }
        var pcm = new byte[2 * frames];
        for (int i = 0; i < frames; i++)
        {
            float value = samples[i];
            if (i < overlap) value = Mathf.Lerp(samples[frames+i], value, (float)i / overlap);
            System.Buffers.Binary.BinaryPrimitives.WriteInt16LittleEndian(pcm.AsSpan(i * 2),
                (short)(Clamp(value, -1, 1) * 32767));
        }
        return new AudioStreamWav {
            Format = AudioStreamWav.FormatEnum.Format16Bits, MixRate = rate, Data = pcm,
            LoopMode = AudioStreamWav.LoopModeEnum.Forward, LoopEnd = frames
        };
    }

    private double MixWater(Machine m, double dt)
    {
        double depth = 0, shear = 0;
        if (m.p.Z < Coast.Blend && m.p.Y < 3 || m.sand.field.Flooded && Abs(m.p.X-Wash.X) < 188 && Abs(m.p.Z-Wash.Z) < 140)
        {
            _ = Foam.Value;
            foreach (var w in m.physics.Wheels)
            {
                if (!w.contact) continue;
                double d = m.sand.soil.Water(w.hit.X, w.hit.Z, w.hit.Y + w.sink).Depth;
                if (d <= 0) continue;
                depth += Min(1, d / .23);
                shear = Max(shear, Abs(w.shear));
            }
        }
        double wet = depth / m.physics.Wheels.Length;
        double rush = Mathf.SmoothStep(.5, 18, m.v.Length() + .33*shear);
        double gain = wet * Sqrt(rush) * volume * .55;
        if (gain > .001 && _water == null)
        {
            _water = new AudioStreamPlayer { Stream = Foam.Value, VolumeDb = -80,
                Bus = players[0].As<AudioStreamPlayer>().Bus };
            AddChild(_water);
            // Share pause, panning and shutdown with the existing transient effects.
            cues.Add(_water);
        }
        if (_water != null)
        {
            _water.VolumeLinear = (float)Mathf.Lerp(_water.VolumeLinear, gain, 1-Exp(-dt*14));
            _water.PitchScale = (float)((.78+.48*rush+.07*drift)*doppler);
            if (gain > .001 && !_water.Playing) _water.Play(rng.RandfRange(0, 6));
            if (gain == 0 && _water.Playing && _water.VolumeLinear < .001) _water.Stop();
        }
        return wet;
    }
}
