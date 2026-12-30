using Godot;
using Slipcrest.Audio;
using Slipcrest.Camera;
using static System.Math;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

public partial class EngineSound : Node
{
    private static readonly AudioStreamGenerator Stream = new() { MixRate = AudioBank.Rate, BufferLength = .09f };
    private readonly RideMixer _mix = new();
    private readonly AudioStreamPlayer[] _channels = new AudioStreamPlayer[4];
    private readonly AudioStreamGeneratorPlayback[] _streams = new AudioStreamGeneratorPlayback[4];
    private RideGame? _game;
    private Vector3 _right;
    private int _kind, _side, _gear;
    private double _gas, _charge, _boost, _effort, _cut, _scatter, _impact, _bump, _landing;
    private bool _started, _clutch, _crash, _loaded, _frozen, _wet, _grounded;
    private bool _running;
    public GArray players = new();
    public int exhaust, lane;
    public double doppler = 1;
    private double _volume, _flutter, _drift, _hold;
    private static ReadOnlySpan<int> Rpm => [1400, 2750, 4600, 7200, 9500, 5200, 5900];
    private static ReadOnlySpan<double> Motor => [1, .91, 1.07, .88, 1.04];
    private Clip Bank(int band) => (Clip)(_kind * 8 + band);

    // The loading screen calls this once. No file access on rider joins.
    public static void buses()
    {
        if (AudioServer.GetBusIndex("Engine") >= 0) return;
        AudioBank.Prepare();
        AudioServer.AddBusEffect(0, new AudioEffectHardLimiter { CeilingDb = -1.2f });
        foreach (string name in Enum.GetNames<Bus>()) BusTo(name, "Master");
        BusTo("Main left", "Body", -.55f);
        BusTo("Main right", "Body", .55f);
    }

    private static void BusTo(string name, string send, float pan = 0)
    {
        AudioServer.AddBus();
        int index = AudioServer.BusCount - 1;
        AudioServer.SetBusName(index, name);
        AudioServer.SetBusSend(index, send);
        if (pan != 0) AudioServer.AddBusEffect(index, new AudioEffectPanner { Pan = pan });
    }

    public void setup(int kind, int side)
    {
        buses();
        _game = GetParent() as RideGame;
        if (_game != null && !_game.session.playing) _history = new short[2 * 12 * AudioBank.Rate];
        _kind = kind;
        _side = side;
        _mix.Collector = exhaust;
        _mix.Pan = side < 0 ? 0 : side == 0 ? -.54 : .54;
        for (int i = 0; i < _channels.Length; i++)
        {
            var player = new AudioStreamPlayer { Stream = Stream, Bus = ((Bus)i).ToString() };
            AddChild(player);
            players.Add(player);
            _channels[i] = player;
        }
        AudioServer.Lock();
        try
        {
            for (int i = 0; i < _channels.Length; i++)
            {
                _channels[i].Play();
                _streams[i] = (AudioStreamGeneratorPlayback)_channels[i].GetStreamPlayback();
                while (_streams[i].CanPushBuffer(RideMixer.Block)) _streams[i].PushBuffer(_mix.Output[i]);
            }
        }
        finally { AudioServer.Unlock(); }
        _running = true;
    }

    public int skips()
    {
        int skips = 0;
        if (_running) foreach (var stream in _streams) skips += stream.GetSkips();
        return skips;
    }

    internal bool Advancing => _running && Array.TrueForAll(_streams, s => s.GetPlaybackPosition() > 0);

    public void set_frozen(bool paused)
    {
        _frozen = paused;
        if (_running) foreach (var player in _channels) player.StreamPaused = paused;
    }

    public override void _ExitTree() => stop();

    public void stop()
    {
        if (!_running) return;
        _running = false;
        EndReplay();
        for (int i = 0; i < _channels.Length; i++)
        {
            _channels[i].StreamPaused = false;
            _channels[i].Stop();
            _streams[i].Dispose();
        }
    }

    public void spatial(Machine listener, Machine other, Vector3 right, double dt)
    {
        var ray = (other.p - listener.p).Normalized();
        double speed = (other.v - listener.v).Dot(ray);
        doppler += (Clamp(343 / (343 + speed), .85, 1.18) - doppler) * (1 - Exp(-12 * dt));
        _mix.Pan = right.Dot(ray) * .78;
        lane = (int)Round(right.Dot(ray) * 2.0);
    }

    private void Loop(Clip clip, Bus bus, double gain, double rate = 1, double pan = 0) =>
        _mix.Play(clip, bus, gain * _volume, rate * doppler, pan, true);

    private void Hit(Clip clip, double gain, double rate = 1, double pan = 0, Bus bus = Bus.Body) =>
        _mix.Play(clip, bus, gain * _volume, rate * doppler * _mix.Between(.94, 1.06), pan);

    private void MotorSound(Machine m, double dt, bool helmet, bool remote)
    {
        double rpm = m.disabled > 0 ? 1400 : Clamp(m.rpm, 900, 11000);
        double throttle = Abs(m.throttle);
        double torque = Abs(m.shaft_torque) / Max(1, m.mass * m.pull * m.physics.Wheels[^1].radius);
        _effort += ((m.grounded ? Min(1, torque) : 0) - _effort) * (1 - Exp(-12 * dt));
        _gas += (throttle - _gas) * (1 - Exp(-dt * (throttle > _gas ? 15 : 8)));
        double power = (.49 + .38 * _gas + .22 * _effort + .17 * m.boost) * (m.clutch_pressed ? .74 : 1);
        if (m.gear_wait > .09) power *= .52;
        _cut -= dt;
        if (rpm > 9330 && _gas > .75)
        {
            if (_cut <= 0) _cut = _mix.Between(.087, .155);
            if (_cut > .075) power *= .57;
        }
        int band = 0;
        while (band < 3 && rpm > Rpm[band + 1]) band++;
        double blend = Mathf.SmoothStep(Rpm[band], Rpm[band + 1], rpm);
        _hold -= dt;
        if (_hold <= 0)
        {
            _hold = _mix.Between(.13, .47);
            _drift = _mix.Between(-.005, .005);
        }
        _flutter += (_drift - _flutter) * (1 - Exp(-dt * 8));
        double pitch = rpm * Motor[m.motor] * (1 + _flutter);
        double pipe = power * (helmet ? .68 : 1);
        // Orbiting the camera brings the front intake and rear pipe across
        // the stereo image in opposite directions.
        double along = _right.Dot(m.basis.Z);
        double rear = (helmet ? -.06 : -.15) - .32 * along;
        double front = .18 + .29 * along;
        Loop(Bank(band), Bus.Engine, pipe * Sqrt(1 - blend), pitch / Rpm[band], rear);
        Loop(Bank(band + 1), Bus.Engine, pipe * Sqrt(blend), pitch / Rpm[band + 1], rear);
        double rev = Mathf.SmoothStep(1700, 4800, rpm);
        Loop(Bank(5), Bus.Engine, .43 * rev * (1 - _gas), pitch / Rpm[5], rear);
        Loop(Bank(6), Bus.Engine, (helmet ? .62 : .29) * _gas * (.4 + .6 * rev), Max(.45, pitch / Rpm[6]), front);
        if (remote) return;

        if (!_started) Hit(Bank(7), .47);
        if (_started && _gear != m.gear) Hit(Clip.Shift, .42);
        if (_started && _clutch != m.clutch_pressed) Hit(Clip.Clutch_In, .29);
        if (_kind == Machine.UTV)
        {
            Loop(Clip.Spool, Bus.Engine, .22 * m.boost, .68 + .65 * m.boost, front);
            if (throttle > .23) _charge = Min(1.2, _charge + dt);
            if (_loaded && throttle < .18 && _boost > .19 && rpm > 3600)
            {
                Hit(Clip.Valve, (.15 + .45 * _boost) * (.4 + .6 * _charge), 1.23 - .2 * _charge, front);
                _charge = 0;
            }
            _boost = Max(m.boost, _boost - dt * 1.4);
        }
        if (throttle > .65) _loaded = true;
        if (throttle < .18) _loaded = false;
        _started = true;
        _gear = m.gear;
        _clutch = m.clutch_pressed;
    }

    public void mix_engine(Machine m, double dt, bool on) => Mix(m, dt, on, 1, false);
    public void mix_engine(Machine m, double dt, bool on, double attenuation) => Mix(m, dt, on, attenuation, true);

    private void Mix(Machine m, double dt, bool on, double attenuation, bool remote)
    {
        if (!_running || _frozen) return;
        Update(m, dt, on, attenuation, remote);
        foreach (var player in _channels) player.VolumeLinear = on ? 1 : 0;
        while (_streams[0].CanPushBuffer(RideMixer.Block) && _streams[1].CanPushBuffer(RideMixer.Block)
            && _streams[2].CanPushBuffer(RideMixer.Block) && _streams[3].CanPushBuffer(RideMixer.Block))
        {
            _mix.Render(RideMixer.Block);
            for (int i = 0; i < _streams.Length; i++) _streams[i].PushBuffer(_mix.Output[i]);
            if (!remote && _history.Length != 0) Remember();
        }
    }

    private void Update(Machine m, double dt, bool on, double attenuation, bool remote)
    {
        _volume = attenuation * (_side < 0 ? .72 : .49);
        if (_kind == Machine.UTV) _volume *= .91;
        _mix.Capacity = remote ? 6 : RideMixer.Limit;
        _mix.Begin();
        if (on)
        {
            int index = Max(0, _side);
            var camera = !remote && _game != null && _game.cameras.Count > index ? _game.cameras[index].As<ChaseCamera>() : null;
            _right = camera?.Basis.X ?? Vector3.Zero;
            bool helmet = camera is { mode: 2, rear: false } && m.disabled <= 0;
            MotorSound(m, dt, helmet, remote);
            if (!remote)
            {
                ContactSound(m, dt);
                Ambience(m, dt, helmet);
                if (_game != null) RaceCues(_game, index);
            }
        }
        else _mix.Clear();
    }
}
