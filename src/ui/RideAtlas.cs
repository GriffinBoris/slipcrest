#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;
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
        var times = cfg.GetValue("atlas", "sundial_v1", Array.Empty<int>());
        _book.Load(times.VariantType == Variant.Type.PackedInt32Array ? times.AsInt32Array() : []);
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
        cfg.SetValue("atlas", "sundial_v1", _book.Milliseconds);
        cfg.SetValue("atlas", "day", daily);
        cfg.SetValue("atlas", "calls", calls);
        cfg.SetValue("atlas", "recovery", @record);
        cfg.SetValue("atlas", "parts", parts);
        cfg.SetValue("atlas", "mileage", xp);
        cfg.SetValue("atlas", "visited", visits);
    }

    public void clear()
    {
        ResetTrails();
        _relief.Clear();
        _courseLines = null;
        road = 0;
        trails = returning = false;
        _target = -1;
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
        StepTrails(g, dt);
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
            // Leave room to bury the stranded chassis without placing
            // it below the moving waterline or on a bare offshore reef.
            if (at.Y < Simulation.Terrain.Coast.Blend &&
                (g.sand.height(at.X, at.Y) < .71 || Simulation.Terrain.Coast.Sample(at.X, at.Y).X < -.2 ||
                 !g.sand.soil.Forest.Clear(at, 3) ||
                 !World.BluffField.Clear(new(at.X, (float)g.sand.height(at.X, at.Y) + .7f, at.Y), 3))) continue;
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
        OpenChart(g);
        index = 0;
        zoom = 0;
        rows = new GArray { new GArray { "Current position", flat(g.riders[0].As<Machine>()), false } };
        _courseLines = null;
        if (g.training || g.@event.kind != RideEvents.FREE)
        {
            OpenCourse(g);
            return;
        }
        // Keep the coast on the first page even when nine riders share pins.
        for (int k = 0; k < CoastDrops.Count; k++)
            if (local(g) || g.inside_area(CoastDrops.Sites[k]))
                rows.Add(new GArray { CoastDrops.Names[k], CoastDrops.Sites[k], true });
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
        for (int i = 0; i < CoastDrops.First; i++)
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

    public Vector2 project(Vector2 p)
    {
        return new Vector2(1050, 440) + (p - center) * 920.0f / (float)span;
    }

    public void guide(Node2D ui, Vector2 size, int i)
    {
        RideGame g = ui.Get("game").As<RideGame>();
        if (!g.hud) return;
        if (stranded == null) GuideTrail(ui, g, i);
        if (!has_pin && stranded == null)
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
