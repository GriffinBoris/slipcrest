#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using System.Globalization;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class RideProbe : RefCounted
{
    // Build verification runs inside a shipped binary. Exercise the embedded data
    // and both players without loading, modifying or saving player settings.
    public static async void verify(RideGame game)
    {
        SceneTree tree = game.GetTree();
        bool ok = Trail.All.Length > 0 && Island.Height(0, 0) > 0 && Island.Height(0, 4000) < 0;
        if (ok)
        {
            foreach (int layout in new int[] { 0, 1, 2 })
            {
                // Measure each layout on the same untracked beach. Garage normally
                // keeps the previous riders' ruts.
                game.sand.Reset();
                game.garage();
                game.layout = layout;
                if (layout != 0)
                {
                    game.press(-2, "down");
                    game.press(-2, "ok");
                    game.press(-2, "down");
                }
                game.press(-2, "ok");
                game.press(-2, "ok");
                if (layout != 0)
                {
                    game.press(-3, "ok");
                }
                int frames = 0;
                long time = (long)Time.GetTicksUsec();
                var line = new double[game.riders.Count];
                var drive = new GArray();
                for (int i = 0; i < line.Length; i++)
                {
                    line[i] = game.riders[i].As<Machine>().p.X;
                    drive.Add(new GArray { 1.0, 0.0, 0.0, 0.0, 0.0, false });
                }
                for (int tick = 0; tick < 840; tick++)
                {
                    // Loose sand no longer holds a heading, so a light hand keeps the line.
                    for (int i = 0; i < line.Length; i++)
                    {
                        Machine m = game.riders[i].As<Machine>();
                        drive[i].AsGodotArray()[2] = Math.Clamp((m.p.X - line[i]) * .03 + m.v.X * .1, -.3, .3);
                    }
                    game.advance(1.0 / 120.0, drive);
                    if (tick % 4 == 0 && !(game.views.Count == 0))
                    {
                        await game.ToSignal(tree, "process_frame");
                        frames += 1;
                    }
                }
                double f = frames * 1000000.0 / Math.Max(1, (int)((long)Time.GetTicksUsec() - time));
                GD.Print("Ride ", RideGame.LAYOUTS[layout].AsString(), " frames ", frames, string.Format(CultureInfo.InvariantCulture, " rate {0:F1}", f));
                foreach (Variant engineValue in game.motors)
                {
                    EngineSound engine = engineValue.As<EngineSound>();
                    GD.Print("  Mixer streams ", engine.players.Count, " skips ", engine.skips());
                    ok = ok && engine.players.Count == 4 && engine.Advancing;
                }
                foreach (Variant mValue in game.riders)
                {
                    Machine m = mValue.As<Machine>();
                    GD.Print(string.Format(CultureInfo.InvariantCulture, "  Rider distance {0:F1} m, best flight {1:F2} s, last jump {2:F2} m, crashes {3}", m.total, m.best_air, m.last_distance, m.crash_count));
                    ok = ok && m.total > 90.0 && m.crash_count == 0;
                }
                ok = ok && game.active == (layout != 0 ? 2 : 1);
            }
            // Ford the river in the packaged game. An export without its survey
            // or with dry water must fail.
            game.garage();
            game.layout = 0;
            game.selection[0] = 2;
            game.site = Places.River;
            game.activity = RideEvents.FREE;
            game.launch();
            var rail = game.riders[0].As<Machine>();
            rail.spawn(new Vector2(-640, -680), -Mathf.Pi / 2);
            int submerged = 0;
            var approach = new GArray { new GArray { .4, 0, 0, 0, 0, false } };
            for (int tick = 0; tick < 1200; tick++)
            {
                game.advance(1.0 / 120.0, approach);
                var tire = rail.physics.Wheels[0];
                if (tire.contact && tire.moisture > .5 && game.sand.soil.WaterLevel(tire.hit.X, tire.hit.Z) > tire.hit.Y + .03)
                    submerged++;
                if (tick % 12 == 0 && game.views.Count != 0)
                    await game.ToSignal(tree, "process_frame");
            }
            GD.Print("Fern River wet ticks ", submerged, ", position ", rail.p);
            ok = ok && rail.p.IsFinite() && submerged > 25;
            game.garage();
            game.cursor = game.rows().IndexOf("Tow rescue");
            game.press(-2, "ok");
            game.press(-3, "ok");
            GArray idle = new GArray { 0.0, 0.0, 0.0, 0.0, 0.0, false };
            GArray pull = new GArray { 1.0, 0.0, 0.0, 0.0, 0.0, false };
            ok = ok && game.training && game.riders[1].As<Machine>().bogged;
            for (int tick = 0; tick < 540; tick++)
            {
                if (tick == 60)
                {
                    game.press(-3, "tow");
                }
                game.advance(1.0 / 120.0, new GArray { tick >= 90 ? pull : idle, idle });
                if (tick % 4 == 0 && !(game.views.Count == 0))
                {
                    await game.ToSignal(tree, "process_frame");
                }
            }
            ok = ok && game.rescue.finished && game.tow.attached && !game.riders[1].As<Machine>().bogged;
            GD.Print("Rescue completed ", game.rescue.finished, string.Format(CultureInfo.InvariantCulture, " in {0:F2} s", game.rescue.elapsed));
            game.garage();
            game.layout = 1;
            game.selection = new GArray { 4, 5 };
            game.activity = RideEvents.DRAG;
            game.weather = 4;
            game.cursor = game.rows().IndexOf("Ride");
            game.press(-2, "ok");
            game.press(-3, "ok");
            for (int tick = 0; tick < 964; tick++)
            {
                game.advance(1.0 / 120.0, new GArray { pull, pull });
                if (tick % 8 == 0 && !(game.views.Count == 0))
                {
                    await game.ToSignal(tree, "process_frame");
                }
            }
            foreach (var r in game.@event.run)
            {
                ok = ok && r.sixty > 0.0 && r.sixty < 4.6;
                GD.Print(string.Format(CultureInfo.InvariantCulture, "Kite Field 0-60 mph  {0:F2} s", r.sixty));
            }
            ok = ok && game.@event.run.Count == 2 && game.riders[0].As<Machine>().kind == 4 && game.riders[1].As<Machine>().kind == 5;
            foreach (string file in new[] { "sunlight", "surf" })
                ok = ok && Godot.FileAccess.FileExists($"res://assets/sand/{file}.bin");
        }
        game.garage();
        GD.Print(ok ? "SLIPCREST READY" : "SLIPCREST CHECK FAILED");
        await game.ToSignal(tree.CreateTimer(.25), "timeout");
        tree.Quit(ok ? 0 : 1);
    }
}
