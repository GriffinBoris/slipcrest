#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using System.Globalization;
using Slipcrest.Audio;
using Slipcrest.Simulation.Vehicles;

namespace Slipcrest.Runtime;

public partial class EngineSound : Node
{
    public const int SHIFT = 0;
    public const int POP = 1;
    public const int VALVE = 2;
    public const int STONES = 3;
    public const int INTAKE = 4;
    // In Machine order. Each engine gets its own complete set of moving layers.
    public static readonly GArray ROAD = new GArray
    {
        GD.Load<AudioStreamWav>("res://assets/audio/wind.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/scrub.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/land.wav")
    };
    public static readonly GArray IDLES = new GArray
    {
        GD.Load<AudioStreamWav>("res://assets/audio/mx_idle.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/atv_idle.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/rail_idle.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/twin_idle.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/utv_idle.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/truck_idle.wav")
    };
    public static readonly GArray MIDS = new GArray
    {
        GD.Load<AudioStreamWav>("res://assets/audio/mx_mid.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/atv_mid.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/rail_mid.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/twin_mid.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/utv_clutch.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/truck_mid.wav")
    };
    public static readonly GArray HIGHS = new GArray
    {
        GD.Load<AudioStreamWav>("res://assets/audio/mx_high.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/atv_high.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/rail_high.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/twin_high.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/utv_roar.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/truck_high.wav")
    };
    public static readonly GArray EXHAUST = new GArray
    {
        GD.Load<AudioStreamWav>("res://assets/audio/mx_pipe.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/atv_pipe.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/rail_pipe.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/twin_pipe.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/utv_triple.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/truck_pipe.wav")
    };
    public static readonly GArray ATTACKS = new GArray
    {
        GD.Load<AudioStreamWav>("res://assets/audio/mx_attack.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/atv_attack.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/rail_attack.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/twin_attack.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/utv_bark.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/surge_a.wav")
    };
    public static readonly AudioStreamWav SOIL = GD.Load<AudioStreamWav>("res://assets/audio/soil.wav");
    public const int LAND = 5;
    public static readonly GArray CUES = new GArray
    {
        GD.Load<AudioStreamWav>("res://assets/audio/dogbox.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/overrun.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/utv_bypass.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/scatter.wav")
    };
    public static readonly GArray TRUCK_SURGES = new GArray { ATTACKS[Machine.TRUCK].As<AudioStreamWav>(), GD.Load<AudioStreamWav>("res://assets/audio/surge_b.wav") };
    public int next_surge = 0;
    public GArray cues = new GArray();
    public int last_gear = 0;
    public double manifold = 0.0;
    public bool throttle_latch = false;
    public double scatter_time = 0.0;
    public double takeup = 0.0;
    public double previous_boost = 0.0;
    public double charge_time = 0.0;
    public double doppler = 1.0;
    public int lane = 0;
    public double effort = 0.0;
    public double cut_time = 0.0;
    public double last_land = 0.0;
    public double last_bump = 0.0;
    public bool frozen = false;
    public const int IDLE_PERIOD = 2304;
    public const int MID_PERIOD = 1764;
    public const int HIGH_PERIOD = 980;
    public static readonly GArray EXHAUST_PERIOD = new GArray { 1960, 1960, 1960, 980, 1960, 1960 };
    public GArray players = new GArray();
    public GArray voices = new GArray();
    public RandomNumberGenerator rng = new RandomNumberGenerator();
    public double drift = 0.0;
    public double target = 0.0;
    public double hold = 0.0;
    public double texture_level = 1.0;
    public double texture_target = 1.0;
    public double previous = 0.0;
    public bool quad = false;
    public double volume = 1.0;
    public int exhaust = 0;
    // The gain curves place the emphasis on the low exhaust. The two-stroke
    // comes on pipe later and the truck retains more body at cruising speed.
    public static readonly GArray MID_GAIN = new GArray { .66, .70, .61, .59, .69, .65 };
    public static readonly GArray TOP_GAIN = new GArray { .56, .30, .46, .34, .35, .62 };
    public static readonly GArray PIPE_GAIN = new GArray { 1.02, 1.04, 1.00, .98, 1.04, 1.01 };
    public static readonly GArray MID_RATE = new GArray { 31.0, 27.0, 24.0, 37.0, 22.0, 23.0 };
    public static readonly GArray HIGH_RATE = new GArray { 54.0, 45.0, 39.0, 57.0, 45.0, 37.0 };
    public static readonly GArray PIPE_RATE = new GArray { 48.0, 44.0, 40.0, 48.0, 45.0, 40.0 };

    private static ReadOnlySpan<double> ModelPitch => [1.0, .749, .60, 1.27, .93, .61];
    private static ReadOnlySpan<double> MotorPitch => [1.0, .87, 1.115, .82, 1.068];
    private static ReadOnlySpan<double> ExhaustGain => [1.0, 1.23, 1.18];
    private static ReadOnlySpan<double> PopGain => [.17, .28, .21];
    private readonly List<MotorVoice> _loops = new(7);
    private readonly List<AudioStreamPlayer> _channels = new(8);

    public void setup(int kind, int side)
    {
        quad = kind != 0;
        exhaust = Math.Clamp(exhaust, 0, 2);
        GArray sources = new GArray { IDLES[kind].As<AudioStreamWav>(), MIDS[kind].As<AudioStreamWav>(), HIGHS[kind].As<AudioStreamWav>() } + ROAD + new GArray { EXHAUST[kind].As<AudioStreamWav>(), SOIL };
        GArray periods = new GArray { IDLE_PERIOD, MID_PERIOD, HIGH_PERIOD, 0, 0, 0, EXHAUST_PERIOD[kind].AsInt32(), 0 };
        rng.Randomize();
        for (int i = 0; i < sources.Count; i++)
        {
            AudioStreamPlayer player = new AudioStreamPlayer();
            AddChild(player);
            player.VolumeDb = -80.0f;
            player.Bus = side >= 0 ? new GArray { "Main left", "Main right" }[side].AsString() : "Master";
            players.Add(player);
            _channels.Add(player);
            if (i == LAND)
            {
                player.Stream = sources[i].As<AudioStreamWav>();
            }
            else
            {
                MotorVoice voice = new MotorVoice(sources[i].As<AudioStreamWav>(), periods[i].AsInt32(), (int)rng.Randi(), i == 6 ? exhaust : 0);
                voices.Add(voice);
                _loops.Add(voice);
                voice.connect_player(player, sources[i].As<AudioStreamWav>().MixRate);
            }
        }
        foreach (Variant wavValue in CUES + new GArray { ATTACKS[kind].As<AudioStreamWav>() })
        {
            AudioStreamWav wav = wavValue.As<AudioStreamWav>();
            AudioStreamPlayer player = new AudioStreamPlayer();
            AddChild(player);
            player.Stream = wav;
            player.Bus = players[0].As<AudioStreamPlayer>().Bus;
            cues.Add(player);
        }
    }

    public int skips()
    {
        int count = 0;
        foreach (Variant voiceValue in voices)
        {
            MotorVoice voice = voiceValue.As<MotorVoice>();
            count += voice.playback.GetSkips();
        }
        return count;
    }

    public void set_frozen(bool paused)
    {
        frozen = paused;
        foreach (Variant playerValue in players + cues)
        {
            AudioStreamPlayer player = playerValue.As<AudioStreamPlayer>();
            player.StreamPaused = paused;
        }
    }

    public void stop()
    {
        // The audio thread needs a chance to retire paused generators when a
        // rider leaves the pause menu for another vehicle or the garage.
        foreach (Variant playerValue in players + cues)
        {
            AudioStreamPlayer player = playerValue.As<AudioStreamPlayer>();
            player.StreamPaused = false;
            player.Stop();
        }
        // The audio server owns the fade. Release the managed reference now,
        // including when the game switches riders without collecting garbage.
        foreach (Variant item in voices)
        {
            var voice = item.As<MotorVoice>();
            voice.playback?.Dispose();
            voice.playback = null;
        }
    }

    public static void buses()
    {
        if (!AudioBank.Ready)
        {
            AudioBank.Prepare();
            AudioServer.AddBus();
            AudioServer.SetBusName(AudioServer.BusCount - 1, "Interface");
        }
        // Decode once during loading so joining a second rider and changing
        // vehicles cannot stall the running generator on its first audio block.
        if (DisplayServer.GetName() != "headless")
        {
            foreach (Variant wavValue in IDLES + MIDS + HIGHS + EXHAUST + new GArray { ROAD[0].As<AudioStreamWav>(), ROAD[1].As<AudioStreamWav>(), SOIL })
            {
                AudioStreamWav wav = wavValue.As<AudioStreamWav>();
                EngineVoice.Warm(wav, 0);
            }
            foreach (Variant wavValue in EXHAUST)
            {
                AudioStreamWav wav = wavValue.As<AudioStreamWav>();
                EngineVoice.Warm(wav, 1);
                EngineVoice.Warm(wav, 2);
            }
        }
        if (AudioServer.GetBusIndex("Main left") >= 0)
        {
            return;
        }
        // Catch overlapping transients from split screen, crashes and breaches.
        AudioEffectHardLimiter ceiling = new AudioEffectHardLimiter();
        ceiling.CeilingDb = -1.2f;
        AudioServer.AddBusEffect(0, ceiling);
        foreach (int channel in new int[] { -2, -1, 1, 2 })
        {
            AudioServer.AddBus();
            int bus = AudioServer.BusCount - 1;
            AudioServer.SetBusName(bus, string.Format(CultureInfo.InvariantCulture, "Nearby {0}", channel));
            AudioServer.SetBusSend(bus, "Master");
            AudioEffectPanner stereo = new AudioEffectPanner();
            stereo.Pan = (float)(channel * .36);
            AudioServer.AddBusEffect(bus, stereo);
        }
        for (int k = 0; k < 2; k++)
        {
            AudioServer.AddBus();
            int i = AudioServer.BusCount - 1;
            AudioServer.SetBusName(i, new GArray { "Main left", "Main right" }[k].AsString());
            AudioServer.SetBusSend(i, "Master");
            AudioEffectPanner pan = new AudioEffectPanner();
            pan.Pan = (float)(k == 0 ? -.56 : .56);
            AudioServer.AddBusEffect(i, pan);
            AudioServer.SetBusVolumeDb(i, -3.0f);
        }
    }

    public void gain(int i, double level, double hz, double dt)
    {
        var a = _channels[i];
        a.VolumeLinear = (float)Mathf.Lerp(a.VolumeLinear, level * volume, 1.0 - Math.Exp(-dt * 19.0));
        a.PitchScale = (float)Mathf.Lerp(a.PitchScale, hz * doppler, 1.0 - Math.Exp(-dt * 18.0));
    }

    public void spatial(Machine listener, Machine other, Vector3 right, double dt)
    {
        Vector3 ray = (other.p - listener.p).Normalized();
        double speed = (other.v - listener.v).Dot(ray);
        doppler = Mathf.Lerp(doppler, Math.Clamp(343.0 / (343.0 + speed), .85, 1.18), 1.0 - Math.Exp(-dt * 12.0));
        double stereo = 2.0 * right.Dot(ray);
        if (Math.Abs(stereo - lane) > .62)
        {
            lane = (int)Math.Round((double)stereo, MidpointRounding.AwayFromZero);
            foreach (Variant channelValue in players + cues)
            {
                AudioStreamPlayer channel = channelValue.As<AudioStreamPlayer>();
                channel.Bus = lane != 0 ? string.Format(CultureInfo.InvariantCulture, "Nearby {0}", lane) : "Master";
            }
        }
    }

    public void play_cue(int which, double amplitude, double rate)
    {
        AudioStreamPlayer player = cues[which].As<AudioStreamPlayer>();
        player.PitchScale = (float)(rate * rng.RandfRange(.924f, 1.078f) * doppler);
        player.VolumeLinear = (float)(volume * amplitude);
        player.Play();
    }

    public void accents(Machine m, double dt, bool on, double pitch)
    {
        double gas = Math.Abs(m.throttle);
        // A short stab of throttle builds less air in the intake than a long pull.
        // Let it discharge between openings so consecutive blips don't all hiss alike.
        if (m.kind == Machine.UTV)
        {
            charge_time = gas > .23 ? Math.Min(1.4, charge_time + dt) : Math.Max(0.0, charge_time - 4.0 * dt);
        }
        double previous_load = manifold;
        manifold = Mathf.Lerp(manifold, gas, 1.0 - Math.Exp(-dt * (gas > manifold ? 11.0 : 6.0)));
        takeup = Math.Max(0.0, takeup - dt);
        scatter_time -= dt;
        double rate = Math.Clamp(.54 + .48 * pitch, .79, 1.21);
        if (!on || m.disabled > 0.0)
        {
            foreach (Variant cueValue in cues)
            {
                AudioStreamPlayer cue = cueValue.As<AudioStreamPlayer>();
                if (cue.Playing)
                {
                    cue.Stop();
                }
            }
            throttle_latch = false;
        }
        else if (last_gear != 0)
        {
            if (last_gear != m.gear)
            {
                play_cue(SHIFT, .22 + .19 * previous_load, rate);
                takeup = .12;
            }
            if (gas - previous_load > .31 && !throttle_latch)
            {
                // Reopening at speed should not trigger a second full launch.
                double opening = Mathf.SmoothStep(2100.0, 5700.0, m.rpm);
                if (m.kind == Machine.TRUCK && m.rpm < 4200.0)
                {
                    cues[INTAKE].As<AudioStreamPlayer>().Stream = TRUCK_SURGES[next_surge].As<AudioStreamWav>();
                    next_surge = 1 - next_surge;
                    play_cue(INTAKE, .48 * gas, .94 + .18 * Mathf.SmoothStep(1400.0, 4200.0, m.rpm));
                }
                else
                {
                    double snap = (.22 + .29 * gas) * Mathf.Lerp(1.0, .26, opening);
                    play_cue(INTAKE, snap, rate * Mathf.Lerp(.93, 1.22, opening));
                }
                throttle_latch = true;
            }
            if (throttle_latch && gas < .23)
            {
                if (m.rpm > 3600.0 && previous_load > .25)
                {
                    if (m.kind == Machine.UTV && previous_boost > .19)
                    {
                        double vent = Mathf.SmoothStep(.19, .90, previous_boost);
                        double release = Mathf.SmoothStep(.08, 1.20, charge_time);
                        double loudness = (.06 + .20 * vent) * Mathf.Lerp(.35, 1.0, release);
                        play_cue(VALVE, loudness, rate * Mathf.Lerp(1.35, 1.0, release));
                        charge_time = 0.0;
                    }
                    else
                    {
                        play_cue(POP, PopGain[exhaust], rate);
                    }
                }
                throttle_latch = false;
            }
            if (gas > .72)
            {
                throttle_latch = true;
            }
            if (m.grounded && scatter_time <= 0.0)
            {
                double edge = Math.Clamp(.4 * m.surface_pulse + .55 * m.side_load + .35 * m.sand_work, 0.0, 1.0);
                if (edge > .23 && (m.v.Length() > 4.0 || m.wheels[m.wheels.Count - 1].As<Tire>().slip > 7.0))
                {
                    play_cue(STONES, rng.RandfRange(.065f, .16f) * edge, rng.RandfRange(.51f, 1.25f));
                    scatter_time = rng.RandfRange(.49f, 1.42f) * (1.14 - .39 * edge);
                }
            }
        }
        last_gear = m.gear;
        previous_boost = Math.Max(m.boost, previous_boost - dt * 1.4);
    }

    public void mix_motor(Machine m, double firing, double idle_speed, double rpm, double intake, double power, double dt)
    {
        int k = m.kind;
        double engaged = Mathf.SmoothStep(1500.0, 3200.0, rpm);
        double running = Mathf.SmoothStep(2350.0, 5100.0, rpm);
        double top_end = Mathf.SmoothStep(k == Machine.TWIN ? 5300.0 : 4100.0, 8130.0, rpm);
        double fill = Mathf.SmoothStep(.12, .71, manifold);
        gain(0, .66 * Math.Sqrt(1.0 - engaged), Math.Min(1.62, idle_speed), dt);
        double middle = MID_GAIN[k].AsDouble() * Math.Sqrt(engaged * (1.0 - running * .93)) * (.66 + .36 * fill);
        gain(1, middle, Math.Clamp(firing / MID_RATE[k].AsDouble(), .7, 2.0), dt);
        double upper = TOP_GAIN[k].AsDouble() * Math.Sqrt(top_end) * intake * (.48 + .52 * fill);
        gain(2, upper, Math.Clamp(firing / HIGH_RATE[k].AsDouble(), .45, 2.25) * (1.0 + drift * .004), dt);
        double pressure = power + .12;
        if (k == Machine.UTV)
        {
            pressure = .79 * power + .13 + .30 * m.boost;
        }
        double outlet = Mathf.Lerp(.27, 1.0, running) * (1.0 - .19 * Mathf.SmoothStep(0.0, .095, takeup));
        double pipe = PIPE_GAIN[k].AsDouble() * ExhaustGain[exhaust];
        gain(6, pipe * pressure * outlet, Math.Clamp(firing / PIPE_RATE[k].AsDouble(), .45, 2.25), dt);
    }

    public void mix_engine(Machine m, double dt, bool on) => mix_engine(m, dt, on, 1.0);
    public void mix_engine(Machine m, double dt, bool on, double attenuation)
    {
        if (players.Count == 0 || frozen)
        {
            return;
        }
        foreach (var voice in _loops) voice.refill();
        hold -= dt;
        if (hold <= 0.0)
        {
            hold = rng.RandfRange(.17f, .69f);
            target = rng.RandfRange(-1.0f, 1.0f);
            texture_target = rng.RandfRange(.87f, 1.13f);
        }
        drift = Mathf.Lerp(drift, target, 1.0 - Math.Exp(-dt * 7.0));
        texture_level = Mathf.Lerp(texture_level, texture_target, 1.0 - Math.Exp(-dt * 5.0));
        volume = on ? .701 * attenuation : 0.0;
        last_land = Math.Max(0.0, last_land - dt);
        double pitch = ModelPitch[m.kind] * MotorPitch[m.motor];
        accents(m, dt, on, pitch);
        double rpm = m.disabled <= 0.0 ? m.rpm : 1320.0;
        // All three recording bands follow one engine speed. A gear change
        // now comes from the drivetrain, with a brief cut in exhaust load.
        double rev = Mathf.SmoothStep(1650.0, 3820.0, rpm);
        double high = Mathf.SmoothStep(4190.0, 6480.0, rpm);
        double load = m.clutch_pressed ? .53 : (m.grounded ? 1.0 : .71);
        // Axle torque changes with wheelspin and grade even at constant throttle.
        // Smooth the impulses so contact jitter doesn't become audio crackle.
        double capacity = m.mass * m.pull * m.wheels[m.wheels.Count - 1].As<Tire>().radius;
        double torque = Math.Clamp(Math.Abs(m.shaft_torque) / Math.Max(1.0, capacity), 0.0, 1.0);
        effort = Mathf.Lerp(effort, m.grounded ? torque : 0.0, 1.0 - Math.Exp(-dt * 12.0));
        double power = (.23 + manifold * (.64 + .17 * effort)) * load;
        power *= 1.0 - .25 * Mathf.SmoothStep(.0, .095, takeup);
        // At the drivetrain's fuel cut, miss short, irregular firing groups.
        cut_time -= dt;
        if (rpm > 9330.0 && manifold > .75 && cut_time <= 0.0)
        {
            cut_time = rng.RandfRange(.09f, .17f);
        }
        if (cut_time > .075)
        {
            power *= 1.0 - .63 * Mathf.SmoothStep(9330.0, 10250.0, rpm);
        }
        if (m.gear_wait > .11)
        {
            power *= .57;
        }
        double speed = Math.Clamp(m.v.Length() / 32.0, 0.0, 1.24);
        double tuning = pitch;
        pitch *= 1.0 + drift * Mathf.Lerp(.022, .007, rev);
        double firing = pitch * Mathf.Lerp((rpm + 1100.0) / 136.0, rpm / 120.0, high);
        // Idle recordings are already near their natural rate. Keep valve
        // chatter audible on lift while the loaded exhaust falls away.
        double idle_speed = firing * IDLE_PERIOD / 44100.0 / Mathf.Lerp(tuning, 1.0, .42);
        double intake = (.36 + .57 * manifold) * load * (m.gear_wait > .11 ? .60 : 1.0);
        mix_motor(m, firing, idle_speed, rpm, intake, power, dt);
        double wind_speed = Math.Clamp((m.v - m.sand.air).Length() / 32.0, 0.0, 1.28);
        gain(3, wind_speed * (.14 + .16 * wind_speed) * texture_level, .69 + wind_speed * .54, dt);
        double water = MixWater(m, dt);
        gain(4, m.grounded ? (1 - .9 * water) * Math.Min(.36, .09 * speed + m.skid * .032 + .26 * Mathf.SmoothStep(4.0, 35.0, Math.Abs(m.wheels[m.wheels.Count - 1].As<Tire>().slip))) : 0.0, .86 + speed * .36, dt);
        // Low, irregular contact noise follows the displaced material. Airborne
        // wheels can still rev, but have no surface to drive this layer.
        double drag = 0.0;
        if (m.grounded && m.disabled <= 0.0)
        {
            double contact = Math.Max(Mathf.SmoothStep(.4, 8.0, m.v.Length()), Mathf.SmoothStep(3.0, 18.0, Math.Abs(m.wheels[m.wheels.Count - 1].As<Tire>().slip)));
            drag = Math.Min(.66, m.sand_work * .39 + m.surface_pulse * .24 + m.side_load * .28) * contact;
        }
        gain(7, drag * texture_level * (1 - .72 * water), .68 - .17 * water + .49 * speed + .13 * Math.Min(1.0, m.skid * .3), dt);
        AudioStreamPlayer thump = players[LAND].As<AudioStreamPlayer>();
        if (!on && thump.Playing)
        {
            thump.Stop();
        }
        bool crash = m.disabled >= Machine.CRASH_TIME - .12;
        if ((m.impact > Math.Max(.13, previous + .02) || (crash && previous < 1.0)) && on && last_land <= 0.0)
        {
            last_land = .18;
            thump.PitchScale = (float)((crash ? .57 : (quad ? .78 : 1.0)) * rng.RandfRange(.91f, 1.08f));
            thump.VolumeLinear = (float)((crash ? .81 : m.impact * .69) * attenuation);
            thump.Play();
        }
        else if (on && m.grounded && last_land <= 0.0 && m.impact < .09)
        {
            // Isolate the attack of a deep bump stop. Shorter and brighter
            // than landing, with a cooldown across the two axles.
            double bump = 0.0;
            foreach (Variant wValue in m.wheels)
            {
                Tire w = wValue.As<Tire>();
                if (w.contact)
                {
                    bump = Math.Max(bump, w.strike);
                }
            }
            if (bump > .58 && last_bump < .32 && m.v.Length() > 4.0)
            {
                last_land = .26;
                thump.PitchScale = quad ? rng.RandfRange(1.31f, 1.63f) : rng.RandfRange(1.62f, 1.88f);
                thump.VolumeLinear = (float)(.17 * bump * attenuation);
                thump.Play();
            }
            last_bump = bump;
        }
        previous = crash ? 1.0 : m.impact;
    }
}
