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
    private double _gas, _charge, _boost, _spin, _effort, _revs, _scatter, _impact, _bump, _landing;
    private bool _started, _clutch, _crash, _loaded, _frozen, _wet;
    private bool _running;
    public GArray players = new();
    public int exhaust, lane;
    public double doppler = 1;
    private double _volume, _flutter, _drift, _hold, _awake;
    // Beats of the exhaust in a second at the red line, and in the recording of
    // the idling engine. A single fires every other turn, a V8 four times a turn.
    // The heavier the crank, the slower it follows a wheel that breaks loose.
    // Blower is the level of a supercharger and Geared the revs at which it runs as recorded.
    private readonly record struct Note(double Top, double Idle, double Chest, double Eager, double Level = 1, double Blower = 0, double Geared = 1);
    private static readonly Note[] Notes =
        [new(105, 15, 0, 15), new(80, 11.5, 0, 13, 1.1), new(185, 32, .3, 7, 1, .5, 10000), new(150, 48, .15, 11), new(195, 27, .35, 10), new(225, 42, .75, 6, 1, .19, 8200)];
    private static ReadOnlySpan<double> Motor => [1, .91, 1.07, .88, 1.04];
    private Clip Idling => (Clip)(_kind * 3);
    private Clip Starter => (Clip)(_kind * 3 + 2);

    // The loading screen calls this once. No file access on rider joins.
    public static void buses()
    {
        if (AudioServer.GetBusIndex("Engine") >= 0) return;
        AudioBank.Prepare();
        // Recordings carry thin whistles up here that nobody wants to hear all day.
        AudioServer.AddBusEffect(0, new AudioEffectLowPassFilter { CutoffHz = 10500, Db = AudioEffectFilter.FilterDB.Filter24Db });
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
        if (_game != null && !_game.session.playing) _history = _game.replay.Recording(side);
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

    private void Hit(Clip clip, double gain, double rate = 1, double pan = 0, Bus bus = Bus.Body, double from = 0) =>
        _mix.Play(clip, bus, gain * _volume, rate * doppler * _mix.Between(.94, 1.06), pan, false, from);

    private void MotorSound(Machine m, double dt, bool helmet, bool remote)
    {
        double rpm = m.disabled > 0 ? 1400 : Clamp(m.rpm, 900, 11000);
        ref readonly var note = ref Notes[_kind];
        _revs = _started ? _revs + (rpm - _revs) * (1 - Exp(-dt * note.Eager)) : rpm;
        rpm = _revs;
        double throttle = Abs(m.throttle);
        double torque = Abs(m.shaft_torque) / Max(1, m.mass * m.pull * m.physics.Wheels[^1].radius);
        _effort += ((m.grounded ? Min(1, torque) : 0) - _effort) * (1 - Exp(-12 * dt));
        _gas += (throttle - _gas) * (1 - Exp(-dt * (throttle > _gas ? 15 : 8)));
        double power = (.38 + .49 * _gas + .22 * _effort + .17 * m.boost) * (m.clutch_pressed ? .74 : 1);
        if (m.gear_wait > .09) power *= .52;
        _hold -= dt;
        if (_hold <= 0)
        {
            _hold = _mix.Between(.13, .47);
            _drift = _mix.Between(-.005, .005);
        }
        _flutter += (_drift - _flutter) * (1 - Exp(-dt * 8));
        double beat = rpm / 9500 * note.Top * Motor[m.motor] * (1 + _flutter);
        double pipe = power * note.Level * (helmet ? .68 : 1);
        // Orbiting the camera brings the front intake and rear pipe across
        // the stereo image in opposite directions.
        double along = _right.Dot(m.basis.Z);
        double rear = (helmet ? -.06 : -.15) - .32 * along;
        double front = .18 + .29 * along;
        double pull = Mathf.SmoothStep(1600, 3400, rpm);
        // The engine catches while the starter still turns it.
        _awake = _started || remote ? _awake + dt : 0;
        double crank = remote ? 0 : (double)AudioBank.Samples[(int)Starter].Length / AudioBank.Rate;
        double caught = Mathf.SmoothStep(.1 * crank, .75 * crank + .01, _awake);
        Loop(Idling, Bus.Engine, .85 * pipe * Sqrt(1 - pull) * caught, beat / note.Idle, rear);
        _mix.Drive(_kind, beat * doppler, _gas * (2 - _gas), pipe * Sqrt(pull) * (.74 + .3 * Min(1, rpm / 8000)) * _volume, rear, note.Chest);
        if (remote) return;

        if (!_started) Hit(Starter, .36);
        if (_started && _gear != m.gear) Hit(Clip.Shift, .13);
        if (_started && _clutch != m.clutch_pressed) Hit(Clip.Clutch_In, .07);
        if (_kind == Machine.UTV)
        {
            // The wheel of the turbo takes a moment to spin up, and sings on as it runs down.
            _spin += (m.boost - _spin) * (1 - Exp(-dt * (m.boost > _spin ? 2.2 : 1.5)));
            Loop(Clip.Spool, Bus.Engine, .065 * _spin * _spin, .6 + _spin * (.4 + .5 * rpm / 9500), front);
            if (throttle > .23) _charge = Min(1.2, _charge + dt);
            if (_loaded && throttle < .18 && _boost > .19 && rpm > 3600)
            {
                Hit(Clip.Valve, (.03 + .07 * _boost) * (.4 + .6 * _charge), 1.05 - .2 * _charge, front);
                _charge = 0;
            }
            _boost = Max(m.boost, _boost - dt * 1.4);
        }
        // The supercharger is geared to the crank and only works hard under load.
        Loop(Clip.Blower, Bus.Engine, note.Blower * Mathf.SmoothStep(1800, 7000, rpm) * (.2 + .8 * _gas), rpm / note.Geared, front);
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
            _mix.Roofed = m.Roofed ? 1 : 0;
            MotorSound(m, dt, helmet, remote);
            if (!remote)
            {
                ContactSound(m, dt);
                Ambience(m, dt);
                if (_game != null) RaceCues(_game, index);
                if (_game?.Deadfall is { } trees) Timber(trees.Sounds, camera?.Position ?? m.p);
            }
        }
        else _mix.Clear();
    }
}
