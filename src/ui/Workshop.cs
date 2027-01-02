#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class Workshop : RefCounted
{
    public static readonly GArray LABELS = new GArray
    {
        "Induction",
        "Final drive",
        "Differential",
        "Compression",
        "Rebound",
        "Paddle size",
        "Wear & heat",
        "Livery",
        "Front PSI",
        "Rear PSI"
    };
    public static readonly GArray OPTIONS = new GArray
    {
        new GArray { "Factory", "Turbo kit", "Supercharger" },
        new GArray { "Standard", "Short", "Tall" },
        new GArray { "Open", "Limited slip", "Locked" },
        new GArray { "Standard", "Soft", "Firm" },
        new GArray { "Standard", "Quick", "Slow" },
        new GArray { "Standard", "Shallow", "Deep" },
        new GArray { "Off", "On" },
        new GArray { "Factory", "Saffron", "Glacier", "Ember", "Midnight", "Sundial" },
        new GArray { "0", "+1", "+2", "+3", "-3", "-2", "-1" },
        new GArray { "0", "+1", "+2", "+3", "-3", "-2", "-1" }
    };
    public static readonly GArray NOTES = new GArray
    {
        "Turbo builds with revs. A blower pulls from down low.",
        "Short pulls harder. Tall stretches each gear.",
        "Lock the rear axle to share torque on uneven ground.",
        "Resist the spring compressing over a bump.",
        "Control how fast the suspension extends again.",
        "Deeper paddles scoop more sand and add drag.",
        "Heat and hard impacts cost power. Service at a stop.",
        "Find 3 landmarks for Glacier and 10 for Ember.",
        "Adjust front pressure to change flotation and steering bite.",
        "Lower rear pressure spreads the load over softer sand."
    };
    public static readonly GArray SLOTS = new GArray { "Build A", "Build B", "Build C" };
    public static readonly GArray EMPTY = new GArray { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
    public long dyno_id = 0;
    public GArray curves => new GArray { _curves[0], _curves[1], _curves[2], _curves[3] };
    private Vector2[][] _curves = new Vector2[4][];
    public Vector2 peak = Vector2.Zero;
    public Vector2 peak_at = Vector2.Zero;
    public Vector2 scale_max = Vector2.Zero;
    private const int PreviewSamples = 300;
    public float[] stroke = new float[PreviewSamples];
    private readonly Vector2[] _trace = new Vector2[PreviewSamples];
    public double preview_time = 0.0;
    public string preview_label = "";
    public long test_id = 0;
    public bool lab = false;
    public bool log_open = false;
    internal sealed class Journal
    {
        internal readonly HashSet<int> Places = [];
        // The longest jump of each machine, in metres.
        internal readonly double[] Jumps = new double[RideGame.RIDES.Count];
        internal double Distance, Mph, Drift, Sliding;
        internal int Rounds;
    }
    internal readonly Journal[] Journals = [new(), new()];
#if DEBUG
    public GArray book => new(Journals.Select(row =>
        (Variant)new GDict { ["places"] = row.Places.ToArray(), ["rounds"] = row.Rounds }));
#endif
    public double visit_delay = 0.0;

    public string _id(int i, int model)
    {
        return string.Format(CultureInfo.InvariantCulture, "p{0}_v{1}", i, model);
    }

    public int slot(RideGame g, int i, int model)
    {
        return Math.Clamp(g.config.GetValue("preset", _id(i, model), 0).AsInt32(), 0, 2);
    }

    public string _key(RideGame g, int i, int model)
    {
        return _id(i, model) + "_" + slot(g, i, model).ToString();
    }

    public GArray _read(GArray data, GArray table)
    {
        GArray result = new GArray();
        for (int j = 0; j < table.Count; j++)
        {
            int v = data is GArray && j < data.Count && data[j].VariantType == Variant.Type.Int ? data[j].AsInt32() : 0;
            result.Add(Math.Clamp(v, 0, table[j].AsGodotArray().Count - 1));
        }
        return result;
    }

    public GArray settings(RideGame g, int i, int model)
    {
        return _read(g.config.GetValue("tune", _key(g, i, model), EMPTY).AsGodotArray(), OPTIONS);
    }

    public void reset(RideGame g)
    {
        g.config.SetValue("tune", _key(g, g.mechanic, g.selection[g.mechanic].AsInt32()), EMPTY.Duplicate());
    }

    public void _change(RideGame g, int direction)
    {
        int i = g.mechanic;
        int model = g.selection[i].AsInt32();
        string current = _key(g, i, model);
        g.config.SetValue("parts", current, g.builds[i].AsGodotArray()[model].AsGodotArray().Duplicate());
        g.config.SetValue("trim", current, g.trims[i].AsGodotArray()[model].AsGodotArray().Duplicate());
        g.config.SetValue("preset", _id(i, model), Mathf.PosMod(slot(g, i, model) + direction, 3));
        string next = _key(g, i, model);
        g.builds[i].AsGodotArray()[model] = _read(g.config.GetValue("parts", next, new GArray()).AsGodotArray(), RideGame.CHOICES);
        g.trims[i].AsGodotArray()[model] = _read(g.config.GetValue("trim", next, new GArray()).AsGodotArray(), RideGame.FINISHES);
    }

    public string value(RideGame g, string title)
    {
        int model = g.selection[g.mechanic].AsInt32();
        if (title == "Build slot")
        {
            return SLOTS[slot(g, g.mechanic, model)].AsString();
        }
        int idx = LABELS.IndexOf(title);
        if (idx < 0)
        {
            return "";
        }
        if (idx == 2 && model == 0)
        {
            return "Single wheel";
        }
        if (idx == 5 && g.builds[g.mechanic].AsGodotArray()[model].AsGodotArray()[0].AsInt32() != 1)
        {
            return "Fit paddles";
        }
        if (idx >= 8 && g.riders.Count != 0)
        {
            var wheels = g.Riders[0].wheels;
            Tire tire = wheels[idx == 8 ? 0 : wheels.Count - 1].As<Tire>();
            return string.Format(CultureInfo.InvariantCulture, "{0:F1} PSI", tire.psi);
        }
        return OPTIONS[idx].AsGodotArray()[settings(g, g.mechanic, model)[idx].AsInt32()].AsString();
    }

    public bool edit(RideGame g, string title, int direction)
    {
        int i = g.mechanic;
        int model = g.selection[i].AsInt32();
        if (title == "Build slot")
        {
            _change(g, direction);
        }
        else if (title is "Performance lab" or "Rider log" or "Back to workshop")
        {
            string last = lab ? "Performance lab" : "Rider log";
            lab = title == "Performance lab";
            log_open = title == "Rider log";
            g.cursor = lab || log_open ? 0 : g.rows().IndexOf(last);
        }
        else if (LABELS.Contains(title))
        {
            int index = LABELS.IndexOf(title);
            if (index == 2 && model == 0)
            {
                return true;
            }
            if (index == 5 && g.builds[i].AsGodotArray()[model].AsGodotArray()[0].AsInt32() != 1)
            {
                g.notify_user("Choose Paddle tires in the workshop first");
                return true;
            }
            GArray setup = settings(g, i, model);
            int n = OPTIONS[index].AsGodotArray().Count;
            if (new GArray { 8, 9 }.Contains(index))
            {
                int trim = StringExtensions.ToInt(OPTIONS[index].AsGodotArray()[setup[index].AsInt32()].AsString());
                setup[index] = Mathf.PosMod(Math.Clamp(trim + direction, -3, 3), 7);
            }
            else if (index == 7)
            {
                int found = Journals[i].Places.Count;
                GArray unlocked = new GArray { 0, 1 };
                if (found >= 3)
                {
                    unlocked.Add(2);
                }
                if (found >= 10)
                {
                    unlocked.Add(3);
                }
                if (g.atlas.xp[model] >= 8046.72 || g.atlas.parts == 63)
                {
                    unlocked.Add(4);
                }
                if (g.atlas.every_track) unlocked.Add(5);
                setup[index] = unlocked[Mathf.PosMod(unlocked.IndexOf(setup[index]) + direction, unlocked.Count)].AsInt32();
            }
            else
            {
                setup[index] = Mathf.PosMod(setup[index].AsInt32() + direction, n);
            }
            g.config.SetValue("tune", _key(g, i, model), setup);
        }
        else
        {
            return false;
        }
        g.showcase();
        return true;
    }

    public void load_book(ConfigFile config)
    {
        for (int i = 0; i < 2; i++)
        {
            string section = string.Format(CultureInfo.InvariantCulture, "journal{0}", i);
            Variant places = config.GetValue(section, "landmarks", Array.Empty<int>());
            Journals[i] = new Journal
            {
                Distance = Math.Max(0.0, config.GetValue(section, "distance", 0.0).AsDouble()),
                Mph = Math.Max(0.0, config.GetValue(section, "mph", 0.0).AsDouble()),
                Drift = Math.Max(0.0, config.GetValue(section, "drift", 0.0).AsDouble()),
                Rounds = Math.Max(0, config.GetValue(section, "rounds", 0).AsInt32())
            };
            if (places.VariantType == Variant.Type.PackedInt32Array) Journals[i].Places.UnionWith(places.AsInt32Array());
            Variant jumps = config.GetValue(section, "jumps", Array.Empty<double>());
            if (jumps.VariantType != Variant.Type.PackedFloat64Array) continue;
            double[] kept = jumps.AsFloat64Array(), best = Journals[i].Jumps;
            for (int kind = 0; kind < Math.Min(kept.Length, best.Length); kind++) best[kind] = Math.Max(0, kept[kind]);
        }
    }

    public void save_book(ConfigFile config)
    {
        for (int i = 0; i < 2; i++)
        {
            string section = string.Format(CultureInfo.InvariantCulture, "journal{0}", i);
            var row = Journals[i];
            config.SetValue(section, "distance", row.Distance);
            config.SetValue(section, "jumps", row.Jumps);
            config.SetValue(section, "mph", row.Mph);
            config.SetValue(section, "drift", row.Drift);
            config.SetValue(section, "rounds", row.Rounds);
            config.SetValue(section, "landmarks", row.Places.ToArray());
        }
    }

    // A hop over a bump is no jump. It shows for a moment after the landing.
    public static bool Landed(Machine m) => m.landing_time > 0 && m.last_air > .49;

    public double longest(int rider, int kind) => Journals[rider].Jumps[kind];

    public void track(RideGame g, double dt)
    {
        visit_delay -= dt;
        for (int i = 0; i < g.active; i++)
        {
            Machine m = g.Riders[i];
            var row = Journals[i];
            row.Distance += dt * m.v.Length();
            if (Landed(m)) row.Jumps[m.kind] = Math.Max(row.Jumps[m.kind], m.last_distance);
            row.Mph = Math.Max(row.Mph, m.speed() * .621371192);
            row.Sliding = m.drift_angle() > .18 && m.grounded && m.disabled <= 0.0 ? row.Sliding + dt : 0.0;
            row.Drift = Math.Max(row.Drift, row.Sliding);
            if (visit_delay > 0.0 || g.@event.kind != 0 || m.disabled > 0.0 || !m.grounded)
            {
                continue;
            }
            Vector2 at = new Vector2(m.p.X, m.p.Z);
            foreach (var site in g.landscape.Sites.Values)
            {
                if (at.DistanceSquaredTo(site.center) > 34.0 * 34.0)
                {
                    continue;
                }
                int key = (int)((long)GD.Hash(new Vector3I(site.key.X, site.key.Y, 0)) & 0x7fffffff);
                if (row.Places.Count >= 8192 || !row.Places.Add(key)) continue;
                string award = row.Places.Count switch
                {
                    3 => "   /   Glacier unlocked",
                    10 => "   /   Ember unlocked",
                    _ => ""
                };
                g.notify_user(string.Format(CultureInfo.InvariantCulture, "P{0}    /    {1}    •    {2} found{3}", i + 1, site.title, row.Places.Count, award));
            }
        }
        if (visit_delay <= 0.0)
        {
            visit_delay = .23;
        }
    }

    public void draw(Node2D ui, Vector2 s)
    {
        RideGame g = ui.Get("game").As<RideGame>();
        Machine m = g.Riders[0];
        Vector2 at = new Vector2((float)(s.X - 742.0), (float)(s.Y - 457.0));
        Vector2 pos = at + new Vector2(34.0f, 45.0f);
        ui.Call("box", at.X, at.Y, 670.0, 405.0, new Color("0a141eee"));
        ui.Call("box", at.X, at.Y, 6.0, 388.0, ui.Get("ORANGE").AsColor());
        if (log_open)
        {
            var row = Journals[g.mechanic];
            ui.Call("txt", pos, string.Format(CultureInfo.InvariantCulture, "RIDER  {0:D2}     /     CAREER", g.mechanic + 1), 34, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
            string[] labels = { "MILES", "TOP SPEED", "LONGEST JUMP", "LONGEST DRIFT", "LANDMARKS", "ROOM FINISHES" };
            string[] values =
            {
                string.Format(CultureInfo.InvariantCulture, "{0:F1}", row.Distance / 1609.344),
                string.Format(CultureInfo.InvariantCulture, "{0} MPH", (int)Math.Round((double)row.Mph, MidpointRounding.AwayFromZero)),
                string.Format(CultureInfo.InvariantCulture, "{0:F0} FT", row.Jumps.Max() / .3048),
                string.Format(CultureInfo.InvariantCulture, "{0:F2} S", row.Drift),
                row.Places.Count.ToString(),
                row.Rounds.ToString()
            };
            for (int k = 0; k < labels.Length; k++)
            {
                Vector2 p = pos + new Vector2((float)(206.0 * (k % 3)), (float)(75.0 + 100.0 * (k / 3)));
                ui.Call("txt", p, labels[k], 18, ui.Get("DIM").AsColor());
                ui.Call("txt", p + new Vector2(0.0f, 44.0f), values[k], 40, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
            }
            ui.Call("txt", pos + new Vector2(0.0f, 285.0f), NOTES[7].AsString(), 21, ui.Get("CYAN").AsColor());
            return;
        }
        if (g.rows()[g.cursor].AsString() == "Livery")
        {
            ui.Call("txt", pos, "TEAM GRAPHICS", 34, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
            ui.Call("txt", pos + new Vector2(580.0f, 0.0f), value(g, "Livery").ToUpperInvariant(), 29, ui.Get("CYAN").AsColor(), ui.Get("DISPLAY").As<Font>(), 2);
            for (int k = 0; k < OPTIONS[7].AsGodotArray().Count; k++)
            {
                Vector2 p = pos + new Vector2(0.0f, 51 + 41 * k);
                int landmarks = k == 2 ? 3 : k == 3 ? 10 : 0;
                bool unlocked = Journals[g.mechanic].Places.Count >= landmarks;
                string requirement = $"{landmarks} LANDMARKS";
                if (k == 4)
                {
                    unlocked = g.atlas.xp[m.kind] >= 8046.72 || g.atlas.parts == 63;
                    requirement = "5 MI OR ALL 6 PARTS";
                }
                if (k == 5)
                {
                    unlocked = g.atlas.every_track;
                    requirement = $"TRACKS    {g.atlas.trail_count} / {Gameplay.TrailBook.Count}";
                }
                ui.Call("txt", p, OPTIONS[7].AsGodotArray()[k].AsString().ToUpperInvariant(), 26, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
                ui.Call("txt", p + new Vector2(577.0f, 0.0f), unlocked ? "AVAILABLE" : requirement, 18, unlocked ? ui.Get("CYAN").AsColor() : ui.Get("DIM").AsColor(), ui.Get("body").As<Font>(), 2);
            }
            ui.Call("txt", pos + new Vector2(0.0f, 318.0f), "Walk around the workshop for a closer look.", 21, ui.Get("PAPER").AsColor());
            return;
        }
        string selection = g.rows()[g.cursor].AsString();
        if (selection is "Compression" or "Rebound")
        {
            draw_travel(ui, pos, m);
            return;
        }
        if (selection is "Front PSI" or "Rear PSI")
        {
            draw_axles(ui, pos, m, selection);
            return;
        }
        if (dyno_id != (long)m.GetInstanceId())
        {
            sweep(m);
        }
        ui.Call("txt", pos, "ENGINE DYNO", 34, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
        ui.Call("txt", pos + new Vector2(586.0f, 0.0f), "ESTIMATE    /    GRAY = STOCK", 17, ui.Get("DIM").AsColor(), ui.Get("body").As<Font>(), 2);
        Vector2 graph = pos + new Vector2(40.0f, 220.0f);
        for (int j = 0; j < 5; j++)
        {
            double y = graph.Y - 38.0 * j;
            ui.Call("box", graph.X, y, 502.0, 1.0, new Color("d7ebff35"));
            ui.Call("txt", new Vector2((float)(graph.X - 6.0), (float)(y + 5.0)), ((int)Math.Round((double)(scale_max.X * j / 4.0), MidpointRounding.AwayFromZero)).ToString(), 15, ui.Get("ORANGE").AsColor(), ui.Get("body").As<Font>(), 2);
            ui.Call("txt", new Vector2((float)(graph.X + 512.0), (float)(y + 5.0)), ((int)Math.Round((double)(scale_max.Y * j / 4.0), MidpointRounding.AwayFromZero)).ToString(), 15, ui.Get("CYAN").AsColor());
        }
        for (int j = 0; j < 5; j++)
        {
            double x = graph.X + 125.5 * j;
            ui.Call("box", x, graph.Y - 152.0, 1.0, 152.0, new Color("d7ebff20"));
            ui.Call("txt", new Vector2((float)x, (float)(graph.Y + 22.0)), (1400 + j * 2200).ToString() + (j == 4 ? " RPM" : ""), 16, ui.Get("DIM").AsColor(), ui.Get("body").As<Font>(), 1);
        }
        for (int i = 0; i < 4; i++)
        {
            Color color = i < 2 ? new Color("d7ebff6a") : (i == 2 ? ui.Get("ORANGE").AsColor() : ui.Get("CYAN").AsColor());
            ui.Call("stroke", translated(_curves[i], graph), color, i < 2 ? 1.5 : 3.0, true);
            if (i >= 2)
            {
                int tick = (int)Math.Round((double)((peak_at[i - 2] - 1400.0) / 88.0), MidpointRounding.AwayFromZero);
                ui.Call("disc", graph + _curves[i][tick], 5.0, color);
            }
        }
        ui.Call("txt", pos + new Vector2(0.0f, 289.0f), string.Format(CultureInfo.InvariantCulture, "{0} HP @ {1} RPM", (int)Math.Round((double)peak.X, MidpointRounding.AwayFromZero), (int)Math.Round((double)peak_at.X, MidpointRounding.AwayFromZero)), 25, ui.Get("ORANGE").AsColor(), ui.Get("DISPLAY").As<Font>());
        ui.Call("txt", pos + new Vector2(590.0f, 289.0f), string.Format(CultureInfo.InvariantCulture, "{0} LB-FT @ {1} RPM", (int)Math.Round((double)peak.Y, MidpointRounding.AwayFromZero), (int)Math.Round((double)peak_at.Y, MidpointRounding.AwayFromZero)), 25, ui.Get("CYAN").AsColor(), ui.Get("DISPLAY").As<Font>(), 2);
        int idx = LABELS.IndexOf(selection);
        ui.Call("txt", pos + new Vector2(0.0f, 335.0f), idx >= 0 ? NOTES[idx].AsString() : "Curves show full load before clutch and tire loss.", 19, ui.Get("PAPER").AsColor());
    }

    public static Vector2[] translated(Vector2[] points, Vector2 at)
    {
        return new Transform2D(0.0f, at) * points;
    }

    public void sweep(Machine m)
    {
        dyno_id = (long)m.GetInstanceId();
        Machine stock = new Machine(m.sand, m.kind);
        _curves = [new Vector2[101], new Vector2[101], new Vector2[101], new Vector2[101]];
        peak = Vector2.Zero;
        scale_max = Vector2.Zero;
        for (int j = 0; j < 101; j++)
        {
            double rpm = 1400.0 + 88.0 * j;
            Vector2 rated = stock.dyno(rpm);
            Vector2 tuned = m.dyno(rpm);
            for (int channel = 0; channel < 2; channel++)
            {
                if (tuned[channel] > peak[channel])
                {
                    peak_at[channel] = (float)rpm;
                    peak[channel] = tuned[channel];
                }
                _curves[channel][j] = new Vector2(j * 5.02f, rated[channel]);
                _curves[channel + 2][j] = new Vector2(j * 5.02f, tuned[channel]);
            }
            scale_max = scale_max.Max(rated).Max(tuned);
        }
        scale_max = (scale_max / 20.0f).Ceil() * 20.0f;
        for (int i = 0; i < 4; i++)
        {
            for (int j = 0; j < 101; j++)
            {
                _curves[i][j].Y *= (float)(-152.0 / scale_max[i % 2]);
            }
        }
    }

    // One sprung corner, same spring and bump/rebound rates as the ride. A
    // short load pulse compresses the chassis. Tires remain on the bay floor.
    public void suspension(Machine m)
    {
        test_id = (long)m.GetInstanceId();
        double mass = m.mass / m.wheels.Count;
        double x = 0.0;
        double v = 0.0;
        for (int i = 0; i < stroke.Length; i++)
        {
            double load = i < 27 ? 1.35 * mass * Machine.G * Math.Sin(Math.PI * i / 27.0) : 0.0;
            double damper = m.damping * (v >= 0.0 ? m.bump_rate : m.rebound_rate);
            v += (load - m.stiffness * x - v * damper) / (mass * 120.0);
            x = Math.Clamp(x + v / 120.0, -m.sag, m.travel);
            if (x >= m.travel || x <= -m.sag)
            {
                v = 0.0;
            }
            stroke[i] = (float)x;
        }
    }

    public void preview(RideGame g, double dt)
    {
        if (g.rigs.Count == 0 || !g.Rigs[0].showroom)
        {
            return;
        }
        VehicleRig rig = g.Rigs[0];
        string title = g.rows()[g.cursor].AsString();
        bool active = title is "Suspension" or "Compression" or "Rebound";
        Machine m = g.Riders[0];
        if (active && (test_id != (long)m.GetInstanceId() || title != preview_label))
        {
            suspension(m);
            preview_time = 0.0;
        }
        preview_label = title;
        preview_time = active && g.shake ? Mathf.PosMod(preview_time + dt, 2.5) : 0.0;
        double target = active ? stroke[(int)(preview_time * 120.0) % PreviewSamples] : 0.0;
        if (!Mathf.IsEqualApprox(rig.test_travel, target))
        {
            rig.test_travel = target;
            rig.sync();
        }
    }

    public void draw_travel(Node2D ui, Vector2 pos, Machine m)
    {
        if (test_id != (long)m.GetInstanceId())
        {
            suspension(m);
        }
        ui.Call("txt", pos, "SUSPENSION TEST", 34, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
        ui.Call("txt", pos + new Vector2(590.0f, 0.0f), "ONE CORNER   /   2.5 S", 17, ui.Get("DIM").AsColor(), ui.Get("body").As<Font>(), 2);
        Vector2 start = pos + new Vector2(0.0f, 206.0f);
        var points = _trace;
        double high = 0.0;
        for (int i = 0; i < stroke.Length; i++)
        {
            points[i] = start + new Vector2(590f * i / (PreviewSamples - 1), (float)(-stroke[i] * 148.0 / m.travel));
            high = Math.Max(high, stroke[i]);
        }
        for (int j = 0; j < 5; j++)
        {
            ui.Call("box", start.X, start.Y - j * 37.0, 590.0, 1.0, new Color("d7ebff46"));
        }
        ui.Call("stroke", points, ui.Get("CYAN").AsColor(), 3.0, true);
        int at = (int)(preview_time * 120.0) % PreviewSamples;
        ui.Call("box", points[at].X, start.Y - 148.0, 1.0, 190.0, ui.Get("DIM").AsColor());
        ui.Call("disc", points[at], 6.0, ui.Get("ORANGE").AsColor());
        ui.Call("txt", pos + new Vector2(0.0f, 293.0f), string.Format(CultureInfo.InvariantCulture, "PEAK  {0:F1} IN    /    TRAVEL  {1:F1} IN    /    SAG  {2:F1} IN", high * ui.Get("INCHES").AsDouble(), m.travel * ui.Get("INCHES").AsDouble(), m.sag * ui.Get("INCHES").AsDouble()), 24, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
        ui.Call("txt", pos + new Vector2(0.0f, 335.0f), "Compression resists the bump. Rebound controls the return.", 19, ui.Get("DIM").AsColor());
    }

    public void draw_axles(Node2D ui, Vector2 pos, Machine m, string title)
    {
        ui.Call("txt", pos, "TIRE PRESSURE", 34, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
        ui.Call("txt", pos + new Vector2(590.0f, 0.0f), "COLD   /   ±3 PSI", 18, ui.Get("DIM").AsColor(), ui.Get("body").As<Font>(), 2);
        for (int j = 0; j < 2; j++)
        {
            Tire wheel = m.wheels[j == 0 ? 0 : m.wheels.Count - 1].As<Tire>();
            Vector2 p = pos + new Vector2(0.0f, (float)(78.0 + j * 114.0));
            Color color = title == LABELS[8 + j].AsString() ? ui.Get("ORANGE").AsColor() : ui.Get("CYAN").AsColor();
            ui.Call("txt", p, j == 0 ? "FRONT" : "REAR", 23, ui.Get("DIM").AsColor(), ui.Get("DISPLAY").As<Font>());
            ui.Call("txt", p + new Vector2(0.0f, 48.0f), string.Format(CultureInfo.InvariantCulture, "{0:F1} PSI", wheel.psi), 42, color, ui.Get("DISPLAY").As<Font>());
            ui.Call("txt", p + new Vector2(585.0f, 2.0f), string.Format(CultureInfo.InvariantCulture, "{0:F0}% CONTACT AREA", 100.0 * wheel.area), 21, color, ui.Get("DISPLAY").As<Font>(), 2);
            ui.Call("box", p.X + 178.0, p.Y + 25.0, 405.0, 13.0, new Color("eef3f539"));
            ui.Call("box", p.X + 178.0, p.Y + 25.0, Math.Min(405.0, 205.0 * wheel.area), 13.0, color);
            ui.Call("box", p.X + 383.0, p.Y + 20.0, 2.0, 23.0, ui.Get("PAPER").AsColor());
        }
        ui.Call("txt", pos + new Vector2(0.0f, 300.0f), "White mark is the standard footprint.", 19, ui.Get("PAPER").AsColor());
        ui.Call("txt", pos + new Vector2(0.0f, 334.0f), NOTES[LABELS.IndexOf(title)].AsString(), 19, ui.Get("DIM").AsColor());
    }
}
