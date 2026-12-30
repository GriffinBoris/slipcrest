#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class RideAtlas : RefCounted
{
    private static readonly string[] Gear = [ "Pump impeller", "Fuel rail", "Oil cooler", "Shock reservoir", "Forged hub", "Radiator core" ];
    public Vector2 pin = Vector2.Zero;
    public bool has_pin = false;
    public bool open = false;
    private readonly record struct Stop(string Name, Vector2 At, bool Travel);
    private readonly List<Stop> _rows = new(24);
#if DEBUG
    // The headless controller tests also inspect the visible choices.
    public GArray rows => new(_rows.Select(row => (Variant)new GArray { row.Name, row.At, row.Travel }));
#endif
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
    private readonly Dictionary<int, Stop> _visits = [];
    internal Vector2? Drop;
    public double @record = 0.0;
    public readonly Vector2[] caches =
    [
        new(-115, 286), new(1080, 807), new(-1003, -1090),
        new(521, -680), new(-894, 1145), new(246, 940)
    ];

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
            foreach (var pair in known.AsGodotDictionary())
            {
                var key = pair.Key.AsString();
                if (!key.StartsWith("0_") || !int.TryParse(key.AsSpan(2), out int id) || pair.Value.VariantType != Variant.Type.Array) continue;
                var row = pair.Value.AsGodotArray();
                if (row.Count != 2 || row[0].VariantType != Variant.Type.String || row[1].VariantType != Variant.Type.Vector2) continue;
                var at = row[1].AsVector2();
                if (Places.Contains(at)) _visits[id] = new(row[0].AsString(), at, false);
            }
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
        var visits = new GDict();
        foreach (var (id, row) in _visits) visits["0_" + id] = new GArray { row.Name, row.At };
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
        Drop = null;
        if (harness != null)
        {
            harness.Free();
            harness = null;
        }
        stranded = null;
        has_pin = false;
        open = false;
        _rows.Clear();
        chart = null;
        sample = 0.0;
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
                g.notify_user(Gear[i] + " recovered    /    +60 CR");
                g.save_stats();
            }
        }
        foreach (Variant siteValue in new GArray(g.landscape.active.Values))
        {
            DesertSite site = siteValue.As<DesertSite>();
            if (_visits.Count < 512 && p.DistanceSquaredTo(site.center) < 1156 && Places.Contains(site.center))
                _visits.TryAdd(site.seed_id, new(site.title, site.center, false));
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
        rng.Seed = (ulong)(calls * 37 + day);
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
        _rows.Clear();
        _rows.Add(new("Current position", flat(g.riders[0].As<Machine>()), false));
        _courseLines = null;
        if (g.training || g.@event.kind != RideEvents.FREE)
        {
            OpenCourse(g);
            return;
        }
        // Start the directory one step past Launch so the coast stays at the top.
        for (int i = 1; i <= Places.All.Length; i++)
        {
            ref readonly var place = ref Places.All[i % Places.All.Length];
            if (place.Id == Places.Heron && !g.sand.field.Flooded) continue;
            if (local(g) || g.inside_area(place.At))
                _rows.Add(new(place.Name, place.At, true));
        }
        if (g.session is RoomRide room)
        {
            var extra = room.rally.extra;
            foreach (var pin in extra.pins)
                _rows.Add(new(extra.name_for(room.room, pin.Key.AsInt32()) + " pin", pin.Value.AsVector2(), false));
        }
        if (local(g))
        {
            for (int i = 0; i < caches.Length; i++)
            {
                if ((parts & (1 << i)) == 0)
                {
                    _rows.Add(new("Salvage   /   " + Gear[i], caches[i], false));
                }
            }
            _rows.AddRange(_visits.Values);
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
