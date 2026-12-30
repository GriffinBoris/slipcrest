using Godot;
using System.Runtime.InteropServices;

namespace Slipcrest.Audio;

// The consecutive engine rows share the same order as Machine and the baker.
internal enum Clip
{
    Mx_Idle, Mx_Low, Mx_Mid, Mx_High, Mx_Limit, Mx_Coast, Mx_Intake, Mx_Start,
    Atv_Idle, Atv_Low, Atv_Mid, Atv_High, Atv_Limit, Atv_Coast, Atv_Intake, Atv_Start,
    Rail_Idle, Rail_Low, Rail_Mid, Rail_High, Rail_Limit, Rail_Coast, Rail_Intake, Rail_Start,
    Twin_Idle, Twin_Low, Twin_Mid, Twin_High, Twin_Limit, Twin_Coast, Twin_Intake, Twin_Start,
    Utv_Idle, Utv_Low, Utv_Mid, Utv_High, Utv_Limit, Utv_Coast, Utv_Intake, Utv_Start,
    Truck_Idle, Truck_Low, Truck_Mid, Truck_High, Truck_Limit, Truck_Coast, Truck_Intake, Truck_Start,
    Shift, Clutch_In, Valve, Spool, Chain, Belt,
    Sand_Slow, Sand_Fast, Carve, Packed, Salt, Rock, Gravel, Mud, Spin, Shallow, Deep, Plane,
    Roost, Scatter, Suction, Clods, Entry, Exit,
    Shock, Rattle, Bottom, Top, Light, Medium, Heavy, Sand_Hit, Rock_Hit, Metal_Hit, Fall,
    Gull, Raven, Birds, Frogs, Canvas, Flag, Crest, Tremor, Breach, Collapse, Wings,
    Click, Confirm, Back, Count, Gate, Finish, Record,
    Thunder, Breeze, Wind, Gale, Blowing, Surf, Ocean, Creek, Marsh, Leaves, Day, Night, Generator, Crusher, Workshop
}

internal static class AudioBank
{
    internal const int Rate = 44100;
    internal static readonly float[][] Samples = new float[Enum.GetValues<Clip>().Length][];
    private static readonly AudioStreamWav[] Waves = new AudioStreamWav[(int)Clip.Thunder];
    internal static AudioStreamWav Wave(Clip clip) => Waves[(int)clip];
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
            var raw = MemoryMarshal.Cast<byte, short>(wav.Data.AsSpan());
            float[] samples = new float[raw.Length];
            for (int i = 0; i < raw.Length; i++) samples[i] = raw[i] / 32768f;
            Samples[(int)clip] = samples;
        }
        Ready = true;
    }
}
