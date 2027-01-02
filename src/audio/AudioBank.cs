using Godot;
using System.Runtime.InteropServices;

namespace Slipcrest.Audio;

// The consecutive engine rows share the same order as Machine and the baker.
internal enum Clip
{
    Mx_Idle, Mx_Pull, Mx_Start, Atv_Idle, Atv_Pull, Atv_Start, Rail_Idle, Rail_Pull, Rail_Start,
    Twin_Idle, Twin_Pull, Twin_Start, Utv_Idle, Utv_Pull, Utv_Start, Truck_Idle, Truck_Pull, Truck_Start,
    Shift, Clutch_In, Valve, Spool, Blower,
    Sand_Slow, Sand_Fast, Carve, Packed, Salt, Rock, Gravel, Mud, Spin, Shallow, Deep, Plane,
    Roost, Scatter, Suction, Clods, Entry, Exit,
    Shock, Bottom, Light, Medium, Heavy, Sand_Hit, Rock_Hit, Metal_Hit, Fall,
    Crack0, Crack1, Crack2, Snap0, Snap1, Snap2, Crown0, Crown1,
    Gull, Raven, Birds, Frogs, Canvas, Flag, Tremor, Breach, Collapse, Wings, Spout,
    Click, Confirm, Back, Count, Gate, Finish, Record,
    Thunder, Breeze, Gale, Surf, Ocean, Creek, Geyser, Boil, Falls, Marsh, Leaves, Day, Night, Generator, Rain, Downpour
}

internal static class AudioBank
{
    internal const int Rate = 44100;
    internal static readonly float[][] Samples = new float[Enum.GetValues<Clip>().Length][];
    private static readonly AudioStreamWav[] Waves = new AudioStreamWav[(int)Clip.Thunder];
    internal static AudioStreamWav Wave(Clip clip) => Waves[(int)clip];
    // These voices play the WAV directly through Godot, outside RideMixer.
    internal static bool Direct(Clip clip) => clip is >= Clip.Tremor and <= Clip.Wings or >= Clip.Click and <= Clip.Record;
    internal static readonly Pull[] Pulls = new Pull[6];
    internal static bool Ready { get; private set; }

    internal static void Prepare()
    {
        if (Ready) return;
        foreach (Clip clip in Enum.GetValues<Clip>())
        {
            string path = "res://assets/audio/" + clip.ToString().ToLowerInvariant();
            if (clip >= Clip.Thunder)
            {
                using var ogg = GD.Load<AudioStreamOggVorbis>(path + ".ogg");
                using var decoder = ogg.InstantiatePlayback();
                decoder.Start();
                var frames = decoder.MixAudio(AudioServer.GetMixRate() / Rate, (int)(Rate * ogg.GetLength()) + 512);
                decoder.Stop();
                if (frames.Length < Rate) throw new InvalidDataException(path);
                Samples[(int)clip] = Array.ConvertAll(frames, pair => pair.X);
                continue;
            }
            var wav = GD.Load<AudioStreamWav>(path + ".wav");
            if (wav.Stereo || wav.MixRate != Rate || wav.Format != AudioStreamWav.FormatEnum.Format16Bits)
                throw new InvalidDataException(path + " must be mono 44.1 kHz PCM16");
            Waves[(int)clip] = wav;
            if (Direct(clip))
            {
                Samples[(int)clip] = [];
                continue;
            }
            var raw = MemoryMarshal.Cast<byte, short>(wav.Data.AsSpan());
            float[] samples = new float[raw.Length];
            for (int i = 0; i < raw.Length; i++) samples[i] = raw[i] / 32768f;
            Samples[(int)clip] = samples;
            if (clip < Clip.Shift && (int)clip % 3 == 1) Pulls[(int)clip / 3] = new Pull(raw, samples);
        }
        Ready = true;
    }
}
