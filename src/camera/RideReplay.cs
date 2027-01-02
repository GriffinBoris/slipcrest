#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using System.Globalization;
using Slipcrest.Camera;
using Slipcrest.Audio;
using Slipcrest.Rendering.Effects;

namespace Slipcrest.Runtime;

public partial class RideReplay : RefCounted
{
    public ReplayHistory history = new ReplayHistory();

    // A swap starts a fresh recording on the same local channel. Its new
    // engine owns the write cursor and reads only the samples it has written.
    private readonly short[][] _recordings = new short[2][];
    internal short[] Recording(int side) =>
        _recordings[Math.Max(0, side)] ??= new short[2 * 12 * AudioBank.Rate];

    public bool live
    {
        get => history.Open;
    }
    public ReplayParticles live_spray;
    public int spray_frame = -1;
    public GArray original = new GArray();
    public int focus = 0;
    public double cursor = 0.0;
    public double yaw = 0.0;
    public double elevation = .25;
    public double radius = 6.8;
    public bool playing = true;
    public int pad = RideControls.LEFT;
    public bool clean = false;
    public double speed = .5;
    public bool taking = false;
    public string last_photo = "";
    private Boom _boom;

    public void reset()
    {
        history.Reset();
        live_spray = null;
        spray_frame = -1;
        original.Clear();
    }

    public void discontinuity()
    {
        history.Cut();
    }

    // Banks and ejecta are one shared world plus one emitter per rider.
    // Save render samples only. Playback never advances the terrain or wheels.
    public ReplayParticles spray_snapshot(SandPlumes bank, GArray plumes, ReplayParticles particles)
    {
        if (bank == null) return null;
        particles ??= new ReplayParticles();
        particles.Capture(bank.dust, bank.grit, plumes);
        return particles;
    }

    public void display_spray(SandPlumes bank, GArray plumes, ReplayParticles particles)
    {
        if (bank != null) particles?.Display(bank.dust, bank.grit, plumes);
    }

    private ReplayParticles Capture(RideGame game, ReplayParticles into)
    {
        var particles = spray_snapshot(game.slough, game.plumes, into);
        particles?.Capture(game.Deadfall);
        return particles;
    }

    private void Display(RideGame game, ReplayParticles particles)
    {
        display_spray(game.slough, game.plumes, particles);
        particles?.Display(game.Deadfall);
    }

    public void @record(RideGame game)
    {
        double time = game.sand.clock;
        if (history.Due(time))
        {
            history.Record(time, game.rigs, Capture(game, history.ParticleBuffer()), game.hunt != null ? game.hunt.snapshot() : new GArray(), game.life);
        }
    }

    public void open(RideGame game, int id)
    {
        if (game.views.Count == 0)
        {
            return;
        }
        if (history.Count == 0)
        {
            @record(game);
        }
        pad = id;
        focus = 0;
        history.CaptureLive();
        original.Clear();
        foreach (Variant camValue in game.cameras)
        {
            ChaseCamera cam = camValue.As<ChaseCamera>();
            original.Add(new GArray { cam.Transform, cam.Fov, cam.CullMask });
        }
        live_spray = Capture(game, null);
        spray_frame = -1;
        game.webbing.Visible = false;
        if (game.@event.ghost != null)
        {
            game.@event.ghost.Visible = false;
        }
        game.panels[1].As<TextureRect>().Visible = false;
        game.views[1].As<SubViewport>().RenderTargetUpdateMode = SubViewport.UpdateMode.Disabled;
        game.panels[0].As<TextureRect>().Size = game.GetViewport().GetVisibleRect().Size;
        game.views[0].As<SubViewport>().Size = game.GetWindow().Size;
        game.cameras[0].As<ChaseCamera>().CullMask = (uint)(1 | 2 | 8 | 16);
        playing = history.Count > 2;
        cursor = history.First;
        yaw = .68;
        elevation = .25;
        radius = 6.8;
        speed = .5;
        clean = false;
        update(game, 0.0);
    }

    public void close(RideGame game)
    {
        if (live)
        {
            foreach (Variant motor in game.motors) motor.As<EngineSound>().EndReplay();
            history.RestoreLive();
            for (int i = 0; i < game.cameras.Count; i++)
            {
                ChaseCamera cam = game.cameras[i].As<ChaseCamera>();
                cam.Transform = original[i].AsGodotArray()[0].As<Transform3D>();
                cam.Fov = original[i].AsGodotArray()[1].AsSingle();
                cam.CullMask = original[i].AsGodotArray()[2].AsUInt32();
            }
            game.hunt.show(game, game.hunt.snapshot());
            if (game.life != null)
            {
                game.life.Display(game.life.Live);
            }
            Display(game, live_spray);
            live_spray = null;
            spray_frame = -1;
            game.webbing.Visible = game.tow.attached;
            game.WaterAt(game.sand.clock);
            game.fields[0].As<GroundMesh>().sync(game.riders[0].As<Machine>().p);
            game.fields[0].As<GroundMesh>().contact(game.rigs);
            game.resize();
        }
        game.mode = RideGame.Mode.PAUSE;
        game.status_time = 0.0;
    }

    public void press(RideGame game, string cmd)
    {
        if (cmd is "back" or "pause")
        {
            close(game);
        }
        else if (cmd == "ok")
        {
            if (cursor >= history.Last)
            {
                cursor = history.First;
            }
            playing = !playing;
        }
        else if (cmd == "cam")
        {
            focus = (focus + 1) % game.active;
        }
        else if (cmd == "hud")
        {
            clean = !clean;
        }
        else if (cmd == "reset" && !taking)
        {
            photo(game);
        }
        else if (cmd == "tow")
        {
            speed = speed < 1.0 ? 1.0 : .5;
        }
    }

    // Forward+ can copy the current frame without draining the GPU queue.
    // Keep Godot's image conversion for other render targets and test captures.
    private static async Task<Image> Capture(ViewportTexture texture)
    {
        var device = RenderingServer.GetRenderingDevice();
        if (device == null) return texture.GetImage();
        var rid = RenderingServer.TextureGetRdTexture(texture.GetRid());
        if (!rid.IsValid) return texture.GetImage();
        using var format = device.TextureGetFormat(rid);
        if (format.Format is not (RenderingDevice.DataFormat.R8G8B8A8Unorm or RenderingDevice.DataFormat.R8G8B8A8Srgb))
            return texture.GetImage();

        var copy = new TaskCompletionSource<byte[]>(TaskCreationOptions.RunContinuationsAsynchronously);
        var ready = Callable.From<byte[]>(copy.SetResult);
        if (device.TextureGetDataAsync(rid, 0, ready) != Error.Ok) return texture.GetImage();
        byte[] pixels = await copy.Task;
        return Image.CreateFromData((int)format.Width, (int)format.Height, false, Image.Format.Rgba8, pixels);
    }

    public async void photo(RideGame game)
    {
        taking = true;
        string file = "";
        try
        {
            await ToSignal(RenderingServer.Singleton, "frame_post_draw");
            if (!GodotObject.IsInstanceValid(game) || game.mode != RideGame.Mode.REPLAY) return;
            string directory = ProjectSettings.GlobalizePath(game.demo ? "res://build/060" : "user://photos");
            DirAccess.MakeDirRecursiveAbsolute(directory);
            file = directory.PathJoin(string.Format(CultureInfo.InvariantCulture, "Slipcrest-{0}-{1}.png", (int)Time.GetUnixTimeFromSystem(), (long)Time.GetTicksMsec()));
            var texture = game.views[0].As<SubViewport>().GetTexture();
            bool immediate = game.demo;
            using Image output = immediate ? texture.GetImage() : await Capture(texture);
            if ((immediate ? output.SavePng(file) : await Task.Run(() => output.SavePng(file))) != Error.Ok) file = "";
        }
        catch (Exception error)
        {
            file = "";
            GD.Print($"No photo: {error.Message}");
        }
        finally
        {
            taking = false;
        }
        last_photo = file;
        if (!GodotObject.IsInstanceValid(game)) return;
        game.notify_user(file != "" ? "Photo saved  •  Slipcrest / photos" : "Photo unavailable");
    }

    public void update(RideGame game, double dt)
    {
        if (!live || history.Count == 0)
        {
            return;
        }
        Vector2 orbit = Vector2.Zero;
        double zoom = 0.0;
        double skip = 0.0;
        if (pad < 0)
        {
            orbit = new Vector2((float)(RideControls.key((int)Key.D) - RideControls.key((int)Key.A)), (float)(RideControls.key((int)Key.W) - RideControls.key((int)Key.S)));
            zoom = RideControls.key((int)Key.E) - RideControls.key((int)Key.Q);
            skip = RideControls.key((int)Key.Right) - RideControls.key((int)Key.Left);
        }
        else
        {
            orbit = new Vector2((float)RideControls.axis(Godot.Input.GetJoyAxis(pad, JoyAxis.RightX)), (float)(-RideControls.axis(Godot.Input.GetJoyAxis(pad, JoyAxis.RightY))));
            zoom = RideControls.axis(Godot.Input.GetJoyAxis(pad, JoyAxis.TriggerLeft)) - RideControls.axis(Godot.Input.GetJoyAxis(pad, JoyAxis.TriggerRight));
            skip = RideControls.axis(Godot.Input.GetJoyAxis(pad, JoyAxis.LeftX));
        }
        if (skip != 0.0)
        {
            playing = false;
        }
        cursor = Math.Clamp(cursor + dt * (playing ? speed : 4.0 * skip), history.First, history.Last);
        if (cursor >= history.Last)
        {
            playing = false;
        }
        for (int i = 0; i < game.motors.Count; i++)
            game.motors[i].As<EngineSound>().Replay(history.Last - cursor, speed, game.audio_on && playing && i == focus);
        int sample = history.Seek(cursor);
        if (sample != spray_frame)
        {
            game.hunt.show(game, history.Hunt(sample));
            if (game.life != null)
            {
                game.life.Display(history.Life(sample));
            }
            Display(game, history.Spray(sample));
            spray_frame = sample;
        }
        Vector3 center = history.Focus(focus) + Vector3.Up * .22f;
        game.desert.replay(game.weather, game.riders, cursor, center);
        game.fields[0].As<GroundMesh>().sync(center);
        game.fields[0].As<GroundMesh>().contact(game.rigs);
        yaw += orbit.X * dt * 2.0;
        elevation = Math.Clamp(elevation + orbit.Y * dt, -.21, 1.45);
        radius = Math.Clamp(radius * Math.Exp(zoom * dt * 1.26), 1.6, 32.0);
        Vector3 offset = new Vector3((float)(Math.Sin(yaw) * Math.Cos(elevation)), (float)Math.Sin(elevation), (float)(-Math.Cos(yaw) * Math.Cos(elevation)));
        ChaseCamera cam = game.cameras[0].As<ChaseCamera>();
        cam.Position = _boom.Stand(game.sand.soil, center, center + offset * (float)radius, .28, cursor, dt, dt > 0);
        cam.LookAt(center, Vector3.Up);
        cam.Fov = 40.0f;
        game.WaterAt(cursor);
    }
}
