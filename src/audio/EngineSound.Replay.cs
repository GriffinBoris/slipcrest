using Godot;
using Slipcrest.Audio;
using static System.Math;

namespace Slipcrest.Runtime;

public partial class EngineSound
{
    // Keep the local submix with the same rolling window as ReplayHistory.
    // The paused generators keep their queues and live cursors unchanged.
    private short[] _history = [];
    private int _next, _written;
    private AudioStreamPlayer? _replay;

    private void Remember()
    {
        var buses = _mix.Output;
        for (int i = 0; i < RideMixer.Block; i++)
        {
            var x = buses[0][i] + buses[1][i] + buses[2][i] + buses[3][i];
            _history[_next++] = (short)Clamp(x.X * 32767, -32767, 32767);
            _history[_next++] = (short)Clamp(x.Y * 32767, -32767, 32767);
            if (_next == _history.Length) _next = 0;
        }
        _written = Min(_written + 2 * RideMixer.Block, _history.Length);
    }

    internal void Replay(double remaining, double speed, bool playing)
    {
        if (!_running || _written == 0) return;
        if (_replay == null)
        {
            byte[] pcm = new byte[2 * _written];
            int start = _written == _history.Length ? _next : 0;
            Buffer.BlockCopy(_history, start * 2, pcm, 0, 2 * (_written - start));
            Buffer.BlockCopy(_history, 0, pcm, 2 * (_written - start), 2 * start);
            _replay = new AudioStreamPlayer
            {
                Stream = new AudioStreamWav { MixRate = AudioBank.Rate, Stereo = true,
                    Format = AudioStreamWav.FormatEnum.Format16Bits, Data = pcm }
            };
            AddChild(_replay);
        }
        double cursor = _written / (2d * AudioBank.Rate) - remaining;
        if (!playing || cursor < 0)
        {
            if (_replay.Playing) _replay.Stop();
            return;
        }
        _replay.PitchScale = (float)speed;
        if (!_replay.Playing || Abs(_replay.GetPlaybackPosition() - cursor) > .12) _replay.Play((float)cursor);
    }

    internal void EndReplay()
    {
        if (_replay == null) return;
        _replay.Stop();
        _replay.QueueFree();
        _replay = null;
    }
}
