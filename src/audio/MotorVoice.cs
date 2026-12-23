#nullable disable
using Godot;
using GDict = Godot.Collections.Dictionary;
using Slipcrest.Audio;

namespace Slipcrest.Runtime;

public partial class MotorVoice : RefCounted
{
    public static GDict generators = new GDict();
    public AudioStreamGeneratorPlayback playback;
    public EngineVoice bank = new EngineVoice();
    public AudioStreamWav source;
    public int collector;
    public int joins
    {
        get => bank.Joins;
    }

    public MotorVoice(AudioStreamWav wav, int cycle, int seed_value) : this(wav, cycle, seed_value, 0) { }
    public MotorVoice() { }
    public MotorVoice(AudioStreamWav wav, int cycle, int seed_value, int exhaust)
    {
        source = wav;
        collector = exhaust;
        bank.Configure(wav, cycle, seed_value, exhaust);
    }

    public static MotorVoice Create(AudioStreamWav wav, int cycle, int seed_value) => new(wav, cycle, seed_value);
    public static MotorVoice Create(AudioStreamWav wav, int cycle, int seed_value, int exhaust) => new(wav, cycle, seed_value, exhaust);
    public void connect_player(AudioStreamPlayer player, int rate)
    {
        if (!generators.ContainsKey(rate))
        {
            AudioStreamGenerator generator = new AudioStreamGenerator();
            generator.MixRate = rate;
            generator.BufferLength = .8f;
            generators[rate] = generator;
        }
        player.Stream = generators[rate].As<AudioStreamGenerator>();
        // Prepare the first block before locking. The audio thread must not
        // read the empty queue between play() and the first push.
        var first = bank.NextBlock();
        AudioServer.Lock();
        try
        {
            player.Play();
            playback = (AudioStreamGeneratorPlayback)player.GetStreamPlayback();
            playback.PushBuffer(first);
        }
        finally
        {
            AudioServer.Unlock();
        }
        refill();
    }

    public void refill()
    {
        while (playback.CanPushBuffer(bank.Maximum))
        {
            var block = bank.NextBlock();
            if (block.Length == 0 || !playback.PushBuffer(block))
            {
                break;
            }
        }
    }
}
