#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;
using Slipcrest.Simulation.Terrain;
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
    private Machine _quad;
    private VehicleRig _rig;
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
        new(2232, 590), new(1284, 980), new(1400, -700),
        new(-2088, -862), new(-1406, 2152), new(288, 488)
    ];

    public void load_data(ConfigFile cfg)
    {
        var times = cfg.GetValue("atlas", "island_times", Array.Empty<int>());
        _book.Load(times.VariantType == Variant.Type.PackedInt32Array ? times.AsInt32Array() : []);
        day = (int)(Time.GetUnixTimeFromSystem() / 86400.0);
        daily_air = .7 + .1 * Mathf.PosMod(day, 6);
        daily = cfg.GetValue("atlas", "day", -1).AsInt32();
        @record = Math.Clamp(cfg.GetValue("atlas", "recovery", 0.0).AsDouble(), 0.0, 86400.0);
        calls = Math.Clamp(cfg.GetValue("atlas", "calls", 0).AsInt32(), 0, 99999);
        parts = cfg.GetValue("atlas", "island_parts", 0).AsInt32() & 63;
        Variant earned = cfg.GetValue("atlas", "mileage", Array.Empty<float>());
        if (earned.VariantType == Variant.Type.PackedFloat32Array && earned.AsFloat32Array().Length == 6)
        {
            xp = earned.AsFloat32Array();
        }
        Variant known = cfg.GetValue("atlas", "island_visited", new GDict());
        if (known.VariantType == Variant.Type.Dictionary && known.AsGodotDictionary().Count <= 512)
        {
            foreach (var pair in known.AsGodotDictionary())
            {
                if (!int.TryParse(pair.Key.AsString(), out int id) || pair.Value.VariantType != Variant.Type.Array) continue;
                var row = pair.Value.AsGodotArray();
                if (row.Count != 2 || row[0].VariantType != Variant.Type.String || row[1].VariantType != Variant.Type.Vector2) continue;
                var at = row[1].AsVector2();
                if (Places.Contains(at)) _visits[id] = new(row[0].AsString(), at, false);
            }
        }
    }

    public void save(ConfigFile cfg)
    {
        cfg.SetValue("atlas", "island_times", _book.Milliseconds);
        cfg.SetValue("atlas", "day", daily);
        cfg.SetValue("atlas", "calls", calls);
        cfg.SetValue("atlas", "recovery", @record);
        cfg.SetValue("atlas", "island_parts", parts);
        cfg.SetValue("atlas", "mileage", xp);
        var visits = new GDict();
        foreach (var (id, row) in _visits) visits[id.ToString(CultureInfo.InvariantCulture)] = new GArray { row.Name, row.At };
        cfg.SetValue("atlas", "island_visited", visits);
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
        _rig?.Free();
        _rig = null;
        _quad = stranded = null;
        has_pin = false;
        open = choosing = false;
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
        Machine m = g.Riders[0];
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
                EndCall();
                has_pin = false;
                g.save_stats();
            }
        }
        foreach (Machine rider in g.Riders)
        {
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
                g.@event.credits += 60;
                g.notify_user(Gear[i] + " recovered    /    +60 CR");
                g.save_stats();
            }
        }
        foreach (var site in g.landscape.Sites.Values)
        {
            if (_visits.Count < 512 && p.DistanceSquaredTo(site.center) < 1156 && Places.Contains(site.center))
                _visits.TryAdd(site.seed_id, new(site.title, site.center, false));
        }
        // The hangar on the old airstrip has a bench and a hose.
        if (p.DistanceTo(Places.Get(Places.Field).At) < 14.0 && m.v.Length() < 1.3 && (m.damage > 0.0 || m.temperature > 85.0))
        {
            m.service();
            g.notify_user("Kite Field    /    Vehicle serviced");
        }
    }

    // The quad waits out of sight. Building it takes longer than a frame.
    internal void Prepare(RideGame g)
    {
        if (_quad != null) return;
        _quad = new Machine(g.sand, Machine.UTILITY);
        if (g.views.Count == 0) return;
        _rig = new VehicleRig { Visible = false };
        g.desert.AddChild(_rig);
        _rig.setup(_quad, true);
    }

    internal void Sync()
    {
        if (stranded == null || _rig == null) return;
        _rig.Visible = true;
        _rig.sync();
    }

    private void EndCall()
    {
        stranded = null;
        if (_rig != null) _rig.Visible = false;
    }

    public void dispatch(RideGame g)
    {
        if (stranded != null)
        {
            g.tow.release();
            EndCall();
            g.notify_user("Recovery cancelled");
            return;
        }
        Machine m = g.Riders[0];
        RandomNumberGenerator rng = new RandomNumberGenerator();
        rng.Seed = (ulong)(calls * 37 + day);
        for (int i = 0; i < 48; i++)
        {
            Vector2 at = flat(m) + Vector2.FromAngle((float)(rng.Randf() * Math.Tau)) * rng.RandfRange(80.0f, 225.0f);
            // Leave room to bury the stranded chassis in sand, clear of trees and
            // walls and above any tide that comes in during the rescue.
            double floor = g.sand.height(at.X, at.Y);
            var body = new Vector3(at.X, (float)floor + .7f, at.Y);
            if (!g.inside_area(at) || floor < 1.6 || g.sand.normal(at.X, at.Y, 1.0).Y < .986 ||
                Island.Share(at.X, at.Y, Simulation.Terrain.Soil.Sand) < .7 ||
                g.sand.soil.WaterLevel(at.X, at.Y) > floor - .6 || !g.sand.soil.Forest.Clear(at, 3) ||
                g.landscape.obstacles.Deepest(body, Vector3.Forward, 3, 0).W > 0) continue;
            origin = at;
            Prepare(g);
            stranded = _quad;
            stranded.service();
            stranded.spawn(at);
            stranded.bury_for_rescue();
            Sync();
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
        _rows.Add(new("Current position", flat(g.Riders[0]), false));
        _courseLines = null;
        if (g.training || g.@event.kind != RideEvents.FREE)
        {
            OpenCourse(g);
            return;
        }
        foreach (ref readonly var place in Places.All)
            if (local(g) || g.inside_area(place.At))
                _rows.Add(new(place.Name, place.At, true));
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
        Machine m = g.Riders[i];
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
