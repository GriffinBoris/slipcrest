using Godot;
using Slipcrest.Audio;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    private AudioStreamPlayer? _buttons;
    private AudioStreamPlayer? _raceSound;

    internal void Cue(Clip sound, float rate = 1)
    {
        if (!audio_on || !AudioBank.Ready || !IsInsideTree() || views.Count == 0) return;
        ref var player = ref (sound < Clip.Count ? ref _buttons : ref _raceSound);
        if (player == null)
        {
            player = new AudioStreamPlayer { Bus = "Interface", VolumeLinear = sound < Clip.Count ? .2f : .43f };
            AddChild(player);
        }
        player.Stream = AudioBank.Wave(sound);
        player.PitchScale = rate;
        player.Play();
    }

    private void MenuSound(string cmd)
    {
        if (mode == Mode.RIDE && cmd != "pause") return;
        if (cmd is "pause" or "back") Cue(Clip.Back);
        else if (cmd == "ok") Cue(Clip.Confirm);
        else if (cmd is "up" or "down" or "left" or "right" or "prev_tab" or "next_tab") Cue(Clip.Click);
    }
}
