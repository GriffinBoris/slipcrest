#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Camera;
using Slipcrest.Gameplay;

namespace Slipcrest.Runtime;

public partial class Hunt : RefCounted
{
    public static readonly GArray SOUNDS = new GArray
    {
        GD.Load<AudioStreamWav>("res://assets/audio/tremor.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/breach.wav"),
        GD.Load<AudioStreamWav>("res://assets/audio/collapse.wav")
    };
    public GArray times = new GArray { Sandworm.TrackingTime(), -.19, Sandworm.BiteTime() - .08 };
    public GArray hunters = new GArray();
    public GArray visuals = new GArray();
    public GArray voices = new GArray();
    public GArray last = new GArray();

    public void clear()
    {
        foreach (Variant viewValue in visuals)
        {
            WormView view = viewValue.As<WormView>();
            view.Free();
        }
        visuals.Clear();
        foreach (Variant bankValue in voices)
        {
            GArray bank = bankValue.AsGodotArray();
            foreach (Variant sValue in bank)
            {
                AudioStreamPlayer s = sValue.As<AudioStreamPlayer>();
                s.Stop();
                s.QueueFree();
            }
        }
        voices.Clear();
        hunters.Clear();
        last.Clear();
    }

    public void begin(RideGame g)
    {
        clear();
        if (!g.worms || !g.event_can_hunt())
        {
            return;
        }
        for (int i = 0; i < g.active; i++)
        {
            Sandworm w = new Sandworm();
            w.Reset(2.0 + i * 7.0);
            w.Side = i == 0 ? 1.0 : -1.0;
            hunters.Add(w);
            last.Add(-100.0);
            GArray bank = new GArray();
            if (g.views.Count != 0)
            {
                foreach (Variant sourceValue in SOUNDS)
                {
                    AudioStreamWav source = sourceValue.As<AudioStreamWav>();
                    AudioStreamPlayer s = new AudioStreamPlayer();
                    s.Stream = source;
                    s.Bus = "Body";
                    if (g.active == 2)
                    {
                        s.Bus = new GArray { "Main left", "Main right" }[i].AsString();
                    }
                    g.AddChild(s);
                    bank.Add(s);
                }
            }
            voices.Add(bank);
        }
    }

    public void freeze(bool on)
    {
        foreach (Variant bankValue in voices)
        {
            GArray bank = bankValue.AsGodotArray();
            foreach (Variant sValue in bank)
            {
                AudioStreamPlayer s = sValue.As<AudioStreamPlayer>();
                s.StreamPaused = on;
            }
        }
    }

    public void reset(int i)
    {
        if (i < hunters.Count)
        {
            hunters[i].As<Sandworm>().Reset(5.0);
            last[i] = -100.0;
            foreach (Variant sValue in voices[i].AsGodotArray())
            {
                AudioStreamPlayer s = sValue.As<AudioStreamPlayer>();
                s.Stop();
            }
        }
    }

    public void step(RideGame g, double dt)
    {
        if (g.mode != RideGame.Mode.RIDE)
        {
            return;
        }
        for (int i = 0; i < hunters.Count; i++)
        {
            if (hunters[i].As<Sandworm>().Tick(g.riders[i].As<Machine>().physics, g.sand.soil, dt))
            {
                if (g.session is RoomRide)
                {
                    ((RoomRide)g.session).unhook(g);
                }
                else
                {
                    g.tow.release();
                }
                g.notify_user("Caught by a sandworm");
                g._rumble(i, g.riders[i].As<Machine>(), 0.0, dt);
            }
        }
    }

    private readonly GArray _quiet = new();

    public Hunt() => _quiet.MakeReadOnly();

    public GArray snapshot()
    {
        if (hunters.Count == 0) return _quiet;
        GArray poses = new GArray();
        foreach (Variant wValue in hunters)
        {
            Sandworm w = wValue.As<Sandworm>();
            poses.Add(w.Snapshot());
        }
        return poses;
    }

    public void show(RideGame g, GArray poses)
    {
        if (g.views.Count == 0)
        {
            return;
        }
        for (int i = 0; i < poses.Count; i++)
        {
            if (poses[i].AsBool() && i >= visuals.Count)
            {
                while (visuals.Count <= i)
                {
                    WormView view = new WormView();
                    g.desert.AddChild(view);
                    visuals.Add(view);
                }
            }
        }
        for (int i = 0; i < visuals.Count; i++)
        {
            visuals[i].As<WormView>().display(i < poses.Count ? poses[i].AsGodotArray() : new GArray(), g.sand);
        }
    }

    public void render(RideGame g)
    {
        GArray poses = snapshot();
        for (int i = 0; i < g.active; i++)
        {
            double framing = 0.0;
            if (i < hunters.Count)
            {
                Sandworm w = hunters[i].As<Sandworm>();
                double t = w.Age;
                if (t >= Sandworm.TrackingTime())
                {
                    double span = w.Strike.DistanceTo(g.riders[i].As<Machine>().p);
                    framing = Mathf.SmoothStep(-1.08, .12, t) * (1.0 - Mathf.SmoothStep(1.8, 3.75, t));
                    framing *= 1.0 - Mathf.SmoothStep(35.0, 100.0, span);
                }
                for (int k = 0; k < voices[i].AsGodotArray().Count; k++)
                {
                    AudioStreamPlayer s = voices[i].AsGodotArray()[k].As<AudioStreamPlayer>();
                    if (!g.audio_on || t < Sandworm.TrackingTime())
                    {
                        s.Stop();
                    }
                    else if (last[i].AsDouble() < times[k].AsDouble() && t >= times[k].AsDouble() && t - times[k].AsDouble() < .65)
                    {
                        s.PitchScale = (float)Math.Clamp(1.0 / w.Scale, .9, 1.08);
                        s.VolumeLinear = (float)new GArray { .39, .65, .61 }[k].AsDouble();
                        s.Play();
                    }
                }
                last[i] = t;
            }
            g.cameras[i].As<ChaseCamera>().breach = framing;
        }
        if (hunters.Count != 0 && g.session is RoomRide)
        {
            ((RoomRide)g.session).append_worms(g, poses);
        }
        show(g, poses);
    }

    internal bool Warns(int i)
    {
        if (i >= hunters.Count) return false;
        Sandworm w = hunters[i].As<Sandworm>();
        return w.Age >= Sandworm.TrackingTime() && w.Age <= Sandworm.BiteTime() && !w.Caught;
    }

    public void warning(Node2D ui, int i, double width)
    {
        if (!Warns(i)) return;
        Sandworm w = hunters[i].As<Sandworm>();
        bool locked = w.Age >= Sandworm.LockTime();
        Color hue = locked ? ui.Get("ORANGE").AsColor() : ui.Get("YELLOW").AsColor();
        double x = Math.Min(180.0, width * .5);
        Machine m = ui.Get("game").As<RideGame>().riders[i].As<Machine>();
        bool blocked = m.bogged || m.disabled > 0.0 || ui.Get("game").As<RideGame>().tow.attached;
        double y = blocked && width < 1130.0 ? 206.0 : 110.0;
        ui.Call("box", x - 147.0, y - 26.0, 294.0, 44.0, new Color("10161dd9"));
        ui.Call("txt", new Vector2((float)x, (float)(y + 4.0)), locked ? "SANDWORM   /   DODGE!" : "SANDWORM   /   TRACKING", 23, hue, ui.Get("DISPLAY").As<Font>(), 1);
        ui.Call("box", x - 147.0, y + 15.0, 294.0 * (Sandworm.BiteTime() - w.Age) / (Sandworm.BiteTime() - Sandworm.TrackingTime()), 4.0, hue);
    }
}
