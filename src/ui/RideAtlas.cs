#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;
using Slipcrest.Camera;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class RideAtlas : RefCounted
{
    public static readonly GArray Gear = new GArray { "Pump impeller", "Fuel rail", "Oil cooler", "Shock reservoir", "Forged hub", "Radiator core" };
    public Vector2 pin = Vector2.Zero;
    public bool has_pin = false;
    public bool open = false;
    public GArray rows = new GArray();
    public int index = 0;
    public Vector2 center = Vector2.Zero;
    public int zoom = 0;
    public double span = 1800.0;
    public ImageTexture chart;
    public Vector2 origin = Vector2.Zero;
    public int calls = 0;
    public Machine stranded;
    public VehicleRig harness;
    public double timer = 0.0;
    public int parts = 0;
    public float[] xp = new float[] { 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f };
    public int daily = -1;
    public int day = 0;
    public double daily_air = 0.0;
    public double sample = 0.0;
    public GDict visits = new GDict();
    public Variant drop = default(Variant);
    public double @record = 0.0;
    public Vector2[] caches = Array.Empty<Vector2>();
    public int world = -1;

    public void load_data(ConfigFile cfg)
    {
        day = (int)(Time.GetUnixTimeFromSystem() / 86400.0);
        daily_air = .7 + .1 * Mathf.PosMod(day, 6);
        daily = cfg.GetValue("atlas", "day", -1).AsInt32();
        @record = Math.Clamp(cfg.GetValue("atlas", "recovery", 0.0).AsDouble(), 0.0, 86400.0);
        calls = Math.Clamp(cfg.GetValue("atlas", "calls", 0).AsInt32(), 0, 99999);
        parts = cfg.GetValue("atlas", "parts", 0).AsInt32() & 63;
        Variant earned = cfg.GetValue("atlas", "mileage", Array.Empty<float>());
        if (earned.VariantType == Variant.Type.PackedFloat32Array && earned.AsFloat32Array().Length == 6)
        {
            xp = earned.AsFloat32Array();
        }
        Variant known = cfg.GetValue("atlas", "visited", new GDict());
        if (known.VariantType == Variant.Type.Dictionary && known.AsGodotDictionary().Count <= 512)
        {
            visits = known.AsGodotDictionary();
        }
    }

    public void save(ConfigFile cfg)
    {
        cfg.SetValue("atlas", "day", daily);
        cfg.SetValue("atlas", "calls", calls);
        cfg.SetValue("atlas", "recovery", @record);
        cfg.SetValue("atlas", "parts", parts);
        cfg.SetValue("atlas", "mileage", xp);
        cfg.SetValue("atlas", "visited", visits);
    }

    public void clear()
    {
        drop = default(Variant);
        if (harness != null)
        {
            harness.Free();
            harness = null;
        }
        stranded = null;
        has_pin = false;
        open = false;
        rows.Clear();
        chart = null;
        sample = 0.0;
    }

    public void generate(int seed_value)
    {
        if (world == seed_value)
        {
            return;
        }
        world = seed_value;
        caches = [];
        RandomNumberGenerator rng = new RandomNumberGenerator();
        rng.Seed = (ulong)(seed_value ^ 0x375b7a);
        for (int i = 0; i < 6; i++)
        {
            Append(ref caches, Machine.SITES[i].AsVector2() + Vector2.FromAngle(rng.RandfRange(.68f, 2.5f)) * rng.RandfRange(145.0f, 350.0f));
        }
    }

    public static Vector2 flat(Machine m)
    {
        return new Vector2(m.p.X, m.p.Z);
    }

    public bool local(RideGame g)
    {
        return !g.session.playing && !g.training && g.@event.kind == RideEvents.FREE;
    }

    public void step(RideGame g, double dt)
    {
        Machine m = g.riders[0].As<Machine>();
        if (stranded != null)
        {
            stranded.step(dt, 0.0, 0.0, 0.0, 0.0, 0.0, false);
            m.collide(stranded);
            timer += dt;
            if (g.tow.attached && flat(stranded).DistanceTo(origin) >= 18.3 && !stranded.bogged)
            {
                g.tow.release();
                calls += 1;
                @record = @record == 0.0 ? timer : Math.Min(@record, timer);
                g.@event.credits += 125;
                g.notify_user(string.Format(CultureInfo.InvariantCulture, "Recovery complete    /    +125 CR    /    {0:F1} s", timer));
                if (harness != null)
                {
                    harness.Free();
                    harness = null;
                }
                stranded = null;
                has_pin = false;
                g.save_stats();
            }
        }
        foreach (Variant riderValue in g.riders)
        {
            Machine rider = riderValue.As<Machine>();
            if (rider.disabled > 0.0)
            {
                continue;
            }
            float previous = xp[rider.kind];
            xp[rider.kind] += (float)(dt * Math.Min(95.0, rider.v.Length()));
            if (previous < 8046.72 && xp[rider.kind] >= 8046.72)
            {
                g.notify_user("Five miles   /   Midnight livery unlocked");
            }
            if (local(g) && daily != day && rider.landing_time > 1.9 && rider.last_air >= daily_air && rider.grounded)
            {
                daily = day;
                g.@event.credits += 75;
                g.notify_user("Daily flight complete    /    +75 CR");
                g.save_stats();
            }
        }
        sample -= dt;
        if (sample > 0.0)
        {
            return;
        }
        sample = .2;
        Vector2 p = flat(m);
        if (has_pin && p.DistanceTo(pin) < 9.0)
        {
            has_pin = false;
        }
        if (!local(g))
        {
            return;
        }
        for (int i = 0; i < caches.Length; i++)
        {
            if ((parts & (1 << i)) != 0)
            {
                continue;
            }
            bool found = false;
            foreach (Variant riderValue in g.riders)
            {
                Machine rider = riderValue.As<Machine>();
                if (rider.grounded && rider.disabled <= 0.0 && flat(rider).DistanceSquaredTo(caches[i]) < 36.0)
                {
                    found = true;
                }
            }
            if (found)
            {
                parts |= 1 << i;
                if (g.outposts != null)
                {
                    g.outposts.salvage(g);
                }
                g.@event.credits += 60;
                g.notify_user(Gear[i].AsString() + " recovered    /    +60 CR");
                g.save_stats();
            }
        }
        foreach (Variant siteValue in new GArray(g.landscape.active.Values))
        {
            DesertSite site = siteValue.As<DesertSite>();
            if (p.DistanceSquaredTo(site.center) < 1156.0)
            {
                string key = g.world_seed.ToString() + "_" + site.seed_id.ToString();
                if (visits.Count < 512)
                {
                    visits[key] = new GArray { site.title, site.center };
                }
            }
        }
        if (p.DistanceTo(District.GARAGE) < 8.0 && m.v.Length() < 1.3 && (m.damage > 0.0 || m.temperature > 85.0))
        {
            m.service();
            g.notify_user("Copper Wells    /    Vehicle serviced");
        }
    }

    public void dispatch(RideGame g)
    {
        if (stranded != null)
        {
            g.tow.release();
            if (harness != null)
            {
                harness.Free();
                harness = null;
            }
            stranded = null;
            g.notify_user("Recovery cancelled");
            return;
        }
        Machine m = g.riders[0].As<Machine>();
        RandomNumberGenerator rng = new RandomNumberGenerator();
        rng.Seed = (ulong)(g.world_seed ^ (calls * 37 + day));
        for (int i = 0; i < 48; i++)
        {
            Vector2 at = flat(m) + Vector2.FromAngle((float)(rng.Randf() * Math.Tau)) * rng.RandfRange(80.0f, 225.0f);
            if (!g.inside_area(at) || g.sand.normal(at.X, at.Y, 1.0).Y < .986 || g.landscape.obstacles.Obstacle(at).LengthSquared() > 0.0)
            {
                continue;
            }
            origin = at;
            stranded = new Machine(g.sand, Machine.UTILITY);
            stranded.spawn(at);
            stranded.bury_for_rescue();
            if (g.views.Count != 0)
            {
                harness = new VehicleRig();
                g.desert.AddChild(harness);
                harness.setup(stranded, true);
                harness.sync();
            }
            timer = 0.0;
            g.resume();
            g.notify_user("Recovery   /   Hook up and tow the quad 60 ft");
            return;
        }
        g.notify_user("No safe recovery site   /   Move and retry");
    }

    public void show(RideGame g)
    {
        open = true;
        index = 0;
        zoom = 0;
        rows = new GArray { new GArray { "Current position", flat(g.riders[0].As<Machine>()), false } };
        if (g.session is RoomRide)
        {
            foreach (Variant id in ((RoomRide)g.session).rally.extra.pins.Keys)
            {
                rows.Add(new GArray
                {
                    ((RoomRide)g.session).rally.extra.name_for(((RoomRide)g.session).room, id.AsInt32()) + " pin",
                    ((RoomRide)g.session).rally.extra.pins[id],
                    false
                });
            }
        }
        for (int j = 0; j < District.NAMES.Count; j++)
        {
            if (local(g) || g.inside_area(District.SITES[j].AsVector2()))
            {
                rows.Add(new GArray { District.NAMES[j].AsString(), District.SITES[j].AsVector2(), true });
            }
        }
        for (int i = 0; i < RideGame.PARK_START + Parks.PLACES.Count; i++)
        {
            if (i == RideGame.MARKED || (i == Parks.WashDrop && !g.sand.field.Flooded))
            {
                continue;
            }
            Vector2 at = g.start_at(i);
            if (local(g) || g.inside_area(at))
            {
                rows.Add(new GArray { g.place_name(i), at, true });
            }
        }
        if (local(g))
        {
            for (int i = 0; i < caches.Length; i++)
            {
                if ((parts & (1 << i)) == 0)
                {
                    rows.Add(new GArray { "Salvage   /   " + Gear[i].AsString(), caches[i], false });
                }
            }
            foreach (Variant key in visits.Keys)
            {
                Variant v = visits[key];
                if (key.AsString().StartsWith(g.world_seed.ToString() + "_") && v.VariantType == Variant.Type.Array && v.AsGodotArray().Count == 2 && v.AsGodotArray()[0].VariantType == Variant.Type.String && v.AsGodotArray()[1].VariantType == Variant.Type.Vector2)
                {
                    rows.Add(new GArray { v.AsGodotArray()[0], v.AsGodotArray()[1], false });
                }
            }
        }
        if (g.views.Count != 0)
        {
            redraw(g);
        }
    }

    public void redraw(RideGame g)
    {
        span = new GArray { 2400.0, 650.0, 17000.0 }[zoom].AsDouble();
        center = rows[index].AsGodotArray()[1].AsVector2();
        Image map = Image.CreateEmpty(184, 144, false, Image.Format.Rgb8);
        // Hillshade uses marching rows. Keep the cursor anchored at chart centre.
        float[] prev = Array.Empty<float>();
        Array.Resize(ref prev, 184);
        double cell = span / 184.0;
        for (int y = 0; y < 144; y++)
        {
            double last = 0.0;
            for (int x = 0; x < 184; x++)
            {
                Vector2 at = center + new Vector2(x - 92, y - 72) * (float)cell;
                double h = g.sand.@base(at.X, at.Y);
                double slope = Math.Clamp((h - last + .65 * (h - prev[x])) / cell, -.55, .55);
                Color ink = new Color("233938").Lerp(new Color("d3a464"), (float)Mathf.SmoothStep(-35.0, 83.0, h));
                double line = Mathf.PosMod(h, 10.0) > 1.1 ? 1.0 : .76;
                map.SetPixel(x, y, ink * (float)(1.0 + slope) * (float)line);
                last = h;
                prev[x] = (float)h;
            }
        }
        chart = ImageTexture.CreateFromImage(map);
    }

    public void press(RideGame g, string cmd)
    {
        if (cmd is "back" or "pause")
        {
            open = false;
        }
        else if (cmd is "up" or "down" or "left" or "right")
        {
            if (cmd is "left" or "right")
            {
                zoom = Mathf.PosMod(zoom + (cmd == "right" ? 1 : -1), 3);
            }
            else
            {
                index = Mathf.PosMod(index + (cmd == "down" ? 1 : -1), rows.Count);
            }
            if (g.views.Count != 0)
            {
                redraw(g);
            }
        }
        else if (cmd == "ok")
        {
            has_pin = index != 0;
            pin = rows[index].AsGodotArray()[1].AsVector2();
            open = false;
            g.resume();
            g.notify_user(has_pin ? (g.session.playing ? "Shared pin   /   " : "Route   /   ") + rows[index].AsGodotArray()[0].AsString() : "Waypoint cleared");
        }
        else if (cmd == "cam" && rows[index].AsGodotArray()[2].AsBool() && local(g) && stranded == null)
        {
            g.tow.release();
            g.replay.reset();
            g.area_center = rows[index].AsGodotArray()[1].AsVector2();
            g.markers.Clear();
            drop = g.area_center;
            for (int i = 0; i < g.active; i++)
            {
                Vector2 p = g.area_center + new Vector2(4 * i, 0);
                g.riders[i].As<Machine>().spawn(p);
                g.hunt.reset(i);
                g.clear_fall(i);
                if (g.cameras.Count != 0)
                {
                    g.cameras[i].As<ChaseCamera>().initialized = false;
                }
            }
            has_pin = false;
            open = false;
            g.resume();
            g.notify_user(rows[index].AsGodotArray()[0].AsString());
        }
    }

    public Vector2 project(Vector2 p)
    {
        return new Vector2(1050, 440) + (p - center) * 920.0f / (float)span;
    }

    public void draw(Node2D ui, Vector2 s)
    {
        RideGame g = ui.Get("game").As<RideGame>();
        ui.Call("box", 0, 0, s.X, s.Y, new Color("080f19fa"));
        ui.Call("mark", 75, 62, 1.0);
        ui.Call("txt", new Vector2(155, 85), string.Format(CultureInfo.InvariantCulture, "FIELD GUIDE    /    {0:D6}", g.world_seed), 23, ui.Get("CYAN").AsColor());
        ui.Call("txt", new Vector2(70, 159), "DESERT MAP", 76, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
        int start = Math.Clamp(index - 4, 0, Math.Max(0, rows.Count - 9));
        for (int j = start; j < Math.Min(start + 9, rows.Count); j++)
        {
            double y = 195.0 + (j - start) * 48.0;
            ui.Call("box", 74, y, 464.0, 44.0, j == index ? ui.Get("ORANGE").AsColor() : new Color("152536"));
            ui.Call("txt", new Vector2(92, (float)(y + 31.0)), rows[j].AsGodotArray()[0].AsString().ToUpperInvariant(), 25, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
            double miles = rows[j].AsGodotArray()[1].AsVector2().DistanceTo(rows[0].AsGodotArray()[1].AsVector2()) / 1609.344;
            ui.Call("txt", new Vector2(520, (float)(y + 30.0)), string.Format(CultureInfo.InvariantCulture, "{0:F1} MI", miles), 18, ui.Get("PAPER").AsColor(), ui.Get("body").As<Font>(), 2);
        }
        Machine m = g.riders[0].As<Machine>();
        ui.Call("txt", new Vector2(74, 676), day != daily ? string.Format(CultureInfo.InvariantCulture, "DAILY    /    {0:F1} S AIR    +75 CR", daily_air) : "DAILY    /    COMPLETE", 26, ui.Get("YELLOW").AsColor(), ui.Get("DISPLAY").As<Font>());
        ui.Call("txt", new Vector2(74, 714), string.Format(CultureInfo.InvariantCulture, "{0}   /   {1:F1} MI   •   {2} RECOVERIES", RideGame.RIDES[m.kind].AsString().ToUpperInvariant(), xp[m.kind] / 1609.344, calls), 21, ui.Get("CYAN").AsColor(), ui.Get("DISPLAY").As<Font>());
        ui.Call("txt", new Vector2(74, 749), "Drive 5 mi per vehicle to unlock Midnight.", 19, ui.Get("DIM").AsColor());
        if (@record > 0.0)
        {
            ui.Call("txt", new Vector2(74, 780), string.Format(CultureInfo.InvariantCulture, "BEST RECOVERY   /   {0:F1} S", @record), 19, ui.Get("CYAN").AsColor(), ui.Get("DISPLAY").As<Font>());
        }
        if (chart != null)
        {
            ui.DrawTextureRect(chart, new Rect2(590, 80, 920, 720), false);
        }
        for (int i = 1; i < 8; i++)
        {
            ui.Call("box", 590 + i * 115, 80, 1, 720, new Color("efeed127"));
            ui.Call("box", 590, 80 + i * 90, 920, 1, new Color("efeed127"));
        }
        for (int i = 0; i < rows.Count; i++)
        {
            Vector2 pos = project(rows[i].AsGodotArray()[1].AsVector2());
            if (!new Rect2(602, 92, 896, 696).HasPoint(pos))
            {
                continue;
            }
            ui.Call("disc", pos, 9.0, ui.Get("INK").AsColor());
            ui.Call("disc", pos, 6.0, i == 0 ? ui.Get("CYAN").AsColor() : (!rows[i].AsGodotArray()[2].AsBool() ? ui.Get("YELLOW").AsColor() : ui.Get("PAPER").AsColor()));
        }
        if (g.session is RoomRide)
        {
            foreach (Variant riderValue in new GArray(((RoomRide)g.session).peers.Values))
            {
                RoomRider rider = riderValue.As<RoomRider>();
                Vector2 pos = project(flat(rider.model));
                if (new Rect2(602, 92, 896, 696).HasPoint(pos))
                {
                    ui.Call("disc", pos, 7.0, ui.Get("ORANGE").AsColor());
                }
            }
        }
        for (int i = 0; i < 32; i++)
        {
            Vector2 origin = new Vector2(1050, 440);
            ui.DrawLine(origin + 19.0f * Vector2.FromAngle((float)(i * Math.Tau / 32.0)), origin + 19.0f * Vector2.FromAngle((float)((i + 1) * Math.Tau / 32.0)), ui.Get("YELLOW").AsColor(), 3.0f, true);
        }
        ui.Call("txt", new Vector2(1050, 403), rows[index].AsGodotArray()[0], 26, ui.Get("PAPER").AsColor(), ui.Get("body").As<Font>(), 1, 5);
        ui.Call("txt", new Vector2(1484, 774), string.Format(CultureInfo.InvariantCulture, "{0:F1} MI ACROSS", span / 1609.344), 22, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>(), 2, 4);
        string hint = "↑ ↓  Place      ‹ ›  Zoom      A / Enter  Pin      B / Esc  Back";
        if (rows[index].AsGodotArray()[2].AsBool() && local(g) && stranded == null)
        {
            hint += "      X / C  Fast travel";
        }
        ui.Call("txt", new Vector2(73, 853), hint, 23, ui.Get("PAPER").AsColor());
    }

    public void guide(Node2D ui, Vector2 size, int i)
    {
        RideGame g = ui.Get("game").As<RideGame>();
        if (!g.hud || (!has_pin && stranded == null))
        {
            return;
        }
        Machine m = g.riders[i].As<Machine>();
        Vector2 goal = stranded != null ? flat(stranded) : pin;
        Vector2 delta = goal - flat(m);
        double relative = Mathf.Wrap(new Vector2(m.basis.Z.X, m.basis.Z.Z).Angle() - delta.Angle(), -Math.PI, Math.PI);
        double x = size.X * .5 - Math.Clamp(relative, -1.0, 1.0) * 248.0;
        string label = string.Format(CultureInfo.InvariantCulture, "{0} FT", (int)Math.Round((double)(delta.Length() / .3048), MidpointRounding.AwayFromZero));
        if (stranded != null)
        {
            if (!g.tow.attached)
            {
                label = delta.Length() > 9.14 ? "QUAD   /   " + label : g.controls.hint(g.controls.slots[0].AsInt32(), "tow") + "    ATTACH";
            }
            else
            {
                label = string.Format(CultureInfo.InvariantCulture, "PULL   /   {0} FT LEFT", (int)Math.Ceiling((double)(Math.Max(0.0, 18.3 - goal.DistanceTo(origin)) / .3048)));
            }
        }
        ui.Call("txt", new Vector2((float)x, (float)(g.rear_view.view != null ? 257.0 : 205.0)), (relative > .46 ? "◀   " : "") + label + (relative < -.46 ? "   ▶" : ""), 25, ui.Get("YELLOW").AsColor(), ui.Get("DISPLAY").As<Font>(), 1, 4);
    }
}
