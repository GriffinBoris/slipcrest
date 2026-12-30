#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using System.Globalization;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class RideProbe : RefCounted
{

    // The exported build and the test drives follow the same line using the
    // actual heading and velocity. Never change the rig or the gate state.
    public static GArray control(Machine m, bool bank, double gas = .9)
    {
        ReadOnlySpan<double> z = [-102, -75, -34, -2, 23, 89, 121];
        ReadOnlySpan<double> x = bank ? [-29, -40, -54, -58, -54, -37, -39] : [-29, -18, -9, -6, -5, -24, -40];
        double speed = Math.Max(4, m.v.Z);
        double ahead = Math.Clamp(6 + speed * 1.03, 15, 42);
        double station = m.p.Z - Wash.Z;
        double target = x[^1];
        for (int i = 1; i < z.Length; i++)
        {
            if (station + ahead >= z[i]) continue;
            target = Mathf.Lerp(x[i - 1], x[i], (station + ahead - z[i - 1]) / (z[i] - z[i - 1]));
            break;
        }
        double course = (Wash.X + target - m.p.X) / ahead;
        double steer = (m.v.X / speed - course) * .81 + m.spin.Y * .19 + (m.basis.Z.X - course) * .63;
        if (!bank && station is > -72 and < -13) gas *= .72;
        return [gas, 0, Math.Clamp(steer, -.85, .85), 0, 0, false];
    }

    // Build verification runs inside a shipped binary. Exercise the embedded data
    // and both players without loading, modifying or saving player settings.
    public static async void verify(RideGame game)
    {
        SceneTree tree = game.GetTree();
        bool ok = game.sand.field.HeightBytes == Sand.N * Sand.N * 2;
        if (ok)
        {
            foreach (int layout in new int[] { 0, 1, 2 })
            {
                // Measure each layout on the same untracked run-up. Garage normally
                // keeps the previous riders' ruts, including their cuts on the lips.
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
                GArray landings = new GArray { 0, 0 };
                for (int tick = 0; tick < 840; tick++)
                {
                    // Loose sand no longer holds a heading, so a light hand keeps the line.
                    for (int i = 0; i < line.Length; i++)
                    {
                        Machine m = game.riders[i].As<Machine>();
                        drive[i].AsGodotArray()[2] = Math.Clamp((m.p.X - line[i]) * .03 + m.v.X * .1, -.3, .3);
                    }
                    game.advance(1.0 / 120.0, drive);
                    for (int i = 0; i < game.riders.Count; i++)
                    {
                        Machine m = game.riders[i].As<Machine>();
                        int jump = landings[i].AsInt32();
                        if (m.launch_count == jump)
                        {
                            continue;
                        }
                        // The lower landing on the first lip adds airtime for the quad.
                        // Verify both takeoffs and landings on the actual course.
                        bool valid = jump < 2 && m.launch_count == jump + 1 && Math.Abs(m.jump_origin.Z - new GArray { 42.0, 89.0 }[jump].AsDouble()) < 8.0 && Math.Abs(m.p.Z - new GArray { 68.0, 115.0 }[jump].AsDouble()) < 10.0 && m.last_peak < 3.0 && m.last_air < (jump == 0 ? 1.35 : 1.2);
                        if (!valid)
                        {
                            GD.Print("Unexpected jump ", jump + 1, " from ", m.jump_origin, " to ", m.p);
                            ok = false;
                        }
                        landings[i] = m.launch_count;
                    }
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
                    // The first two smaller Launch Valley jumps land within seven seconds.
                    ok = ok && m.total > 120.0 && m.best_air > .85 && m.launch_count == 2;
                    ok = ok && m.last_distance > 20.0 && m.crash_count == 0;
                }
                ok = ok && game.active == (layout != 0 ? 2 : 1);
            }
            // Cross the new course in the packaged game. An export with a
            // missing survey, dry local bed or inactive gates must fail.
            game.garage();
            game.layout = 0;
            game.selection[0] = 2;
            game.activity = RideEvents.HERON;
            game.cursor = game.rows().IndexOf("Ride");
            game.press(-2, "ok");
            var rail = game.riders[0].As<Machine>();
            var route = game.@event.run[0];
            int submerged = 0;
            var approach = new GArray { new GArray() };
            for (int tick = 0; tick < 2160 && rail.p.Z < HeronRun.Finish.Y; tick++)
            {
                approach[0] = control(rail, false);
                game.advance(1.0 / 120.0, approach);
                var tire = rail.physics.Wheels[0];
                if (tire.contact && tire.moisture > .96 && tire.hit.Y < Simulation.Terrain.Wash.Level - .05)
                    submerged++;
                if (tick % 12 == 0 && game.views.Count != 0)
                    await game.ToSignal(tree, "process_frame");
            }
            GD.Print("Heron Fork gates ", route.Fork?.Next, ", wet ticks ", submerged, ", position ", rail.p);
            ok = ok && route.Fork?.Line == HeronRun.Ford && route.Fork.Next == HeronRun.Count &&
                submerged > 25 && rail.crash_count == 0;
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
                GD.Print(string.Format(CultureInfo.InvariantCulture, "Mirage Flats 0-60 mph  {0:F2} s", r.sixty));
            }
            ok = ok && game.@event.run.Count == 2 && game.riders[0].As<Machine>().kind == 4 && game.riders[1].As<Machine>().kind == 5;

            // Exercise the coast in the shipped data, including a real
            // powered crossing. Missing optional render payloads also fail
            // the headless platform checks before a build can go live.
            game.garage();
            game.layout = 0;
            game.weather = 0;
            game.site = Places.Alder;
            game.activity = RideEvents.FREE;
            game.selection[0] = 2;
            game.launch();
            rail = game.riders[0].As<Machine>();
            submerged = 0;
            approach[0] = new GArray { .9, 0, 0, 0, 0, false };
            for (int tick = 0; tick < 1800 && rail.p.Z < -2286; ++tick)
            {
                game.advance(1.0 / 120.0, approach);
                var tire = rail.physics.Wheels[0];
                if (tire.contact && tire.moisture > .85 && tire.hit.Y < -.05) ++submerged;
            }
            var open = Simulation.Terrain.Coast.Exposure(0, -2604);
            var lee = Simulation.Terrain.Coast.Exposure(-530, -2652);
            bool optics = Godot.FileAccess.FileExists("res://assets/sand/spindrift.bin") &&
                Godot.FileAccess.FileExists("res://assets/sand/sunlight.bin") &&
                Godot.FileAccess.FileExists("res://assets/sand/surf.bin");
            GD.Print("Kestrel Coast wet ticks ", submerged, ", position ", rail.p, ", crest exposure ", open.Y, "/", lee.Y);
            ok = ok && rail.p.IsFinite() && rail.p.Z >= -2286 && rail.crash_count == 0 &&
                submerged > 20 && open.Y > .98 && lee.Y < .5 && optics;
        }
        game.garage();
        GD.Print(ok ? "SLIPCREST READY" : "SLIPCREST CHECK FAILED");
        await game.ToSignal(tree.CreateTimer(.25), "timeout");
        tree.Quit(ok ? 0 : 1);
    }
}
