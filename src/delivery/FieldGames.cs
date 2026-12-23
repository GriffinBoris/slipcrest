#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using System.Globalization;
using Slipcrest.Camera;
using Slipcrest.Delivery;
using Slipcrest.Gameplay;
using Slipcrest.Storage;

namespace Slipcrest.Runtime;

public partial class FieldGames : RefCounted
{
    public const int MX = 7;
    public BasinCircuit circuit = new BasinCircuit();
    public FieldGarage profile = new FieldGarage();
    public string storage
    {
        get => profile.Storage;
        set => profile.Storage = value;
    }
    public bool dirty
    {
        get => profile.Dirty;
        set => profile.Dirty = value;
    }
    public bool save_error
    {
        get => profile.SaveError;
    }
    public static readonly GArray FLEET = new GArray { "MX 450", "ATV 700", "Sand Rail 1600", "Dune Twin 350", "Turbo UTV", "Trophy Truck", "Expedition 4×4" };
    public static readonly GArray TRIM = new GArray
    {
        "Vehicle",
        "Acceleration",
        "Speed gearing",
        "Engine",
        "Power map",
        "Tires",
        "Suspension",
        "Induction",
        "Paint",
        "Restore defaults"
    };
    public static readonly GArray PAINT = new GArray { "Factory", "Ember", "Glacier", "Volt", "Graphite" };
    public static readonly GArray MENU = new GArray { "Six Pack", "Titan Bowl", "Wall Run", "Kite Ridge", "Salt Flats", "Truck tag", "Back to district", "Red Basin MX" };
    public static readonly GArray GUIDE = new GArray
    {
        "Link six landings down the marked rhythm lane.",
        "Carve the bowl and earn points for clean rotations.",
        "Carry speed up the face, then turn across the wall.",
        "Use the pennants to line up the stepped jumps.",
        "Test your launch, 0–60 and best speed on the dry lake.",
        "60 seconds. Touch the truck, then evade it. Escape longest to win.",
        "Return to the service lane at Copper Wells.",
        "Two timed laps. Cross each pair of flags in order."
    };
    public static readonly GArray HINTS = new GArray
    {
        "Change vehicles here. Every build keeps its own settings.",
        "Pull and throttle response. More can break traction.",
        "Taller gears trade launch force for more wheel speed.",
        "Change the shape of the torque curve.",
        "Set how quickly the motor delivers its power.",
        "Paddles dig in sand. Hardpack rolls better on firm lanes.",
        "Plush absorbs chatter. Firm handles hard landings.",
        "Turbo builds boost. A blower pulls at low revs.",
        "Change graphics on this build.",
        "Return this vehicle to its starting setup."
    };
    public static readonly GArray DEFAULT = new GArray { 0, 3, 3, 0, 0, 0, 0, 0, 0, 0 };
    public static readonly Vector2 ORIGIN = new Vector2(11469.0f, -450.0f);
    public const double RADIUS = 94.0;
    public GArray builds
    {
        get => profile.Builds;
    }
    public int car
    {
        get => profile.Selected;
        set => profile.Selected = value;
    }
    public RaceRun style = new RaceRun();
    public int activity = -1;
    public FieldSession stats = new FieldSession();
    public int screen = 0;
    public int row = 0;
    public double orbit = .25;
    public RideGame game;
    public DeliveryRoute route;
    public Works assets;

    public void init(RideGame g, DeliveryRoute r, Works w)
    {
        game = g;
        route = r;
        assets = w;
    }

    public string value(int i)
    {
        int v = builds[car].AsGodotArray()[i].AsInt32();
        if (i == 0)
        {
            return FLEET[car].AsString();
        }
        else if (i == 1 || i == 2)
        {
            return string.Format(CultureInfo.InvariantCulture, "{0}%", 80 + 10 * v);
        }
        else if (i == 3)
        {
            return RideGame.CHOICES[1].AsGodotArray()[v].AsString();
        }
        else if (i == 4)
        {
            return RideGame.CHOICES[2].AsGodotArray()[v].AsString();
        }
        else if (i == 5)
        {
            return RideGame.CHOICES[0].AsGodotArray()[v].AsString();
        }
        else if (i == 6)
        {
            return RideGame.CHOICES[3].AsGodotArray()[v].AsString();
        }
        else if (i == 7)
        {
            return Workshop.OPTIONS[0].AsGodotArray()[v].AsString();
        }
        else if (i == 8)
        {
            return PAINT[v].AsString();
        }
        else
        {
            return "Reset";
        }
    }

    // Scale once on a freshly constructed machine. The same numbers drive
    // launch, clutch torque, shifts and the workshop's gearing readout.
    public static void tune(Machine m, GArray v)
    {
        m.physics.TuneField(v[0].AsInt32(), v[1].AsInt32(), v[2].AsInt32());
    }

    public static double redline(Machine m)
    {
        return m.physics.RedlineMph();
    }

    public void install()
    {
        GArray v = builds[car].AsGodotArray();
        int model = Math.Min(car, 5);
        game.trims[0].AsGodotArray()[model].AsGodotArray()[1] = v[8].AsInt32();
        game.selection[0] = model;
        game.builds[0].AsGodotArray()[model] = new GArray { v[5].AsInt32(), v[3].AsInt32(), v[4].AsInt32(), v[6].AsInt32(), 0 };
        // A replacement owns different nodes, suspension and particle banks.
        if (game.session.playing)
        {
            ((RoomRide)game.session).unhook(game);
            ((RoomRide)game.session).discontinuity(game);
        }
        game.replay.reset();
        game.hunt.reset(0);
        Machine prior = game.riders[0].As<Machine>();
        game.riders[0] = game.replace_player(0, prior);
        Machine m = game.riders[0].As<Machine>();
        m.equip(new GArray { v[7].AsInt32(), 0, 0, 0, 0, 0, 0, v[8].AsInt32() });
        tune(m, v);
        m.spawn(new Vector2(m.p.X, m.p.Z), Math.Atan2(m.basis.Z.X, m.basis.Z.Z));
        if (game.session.playing)
        {
            game.session.link.mine = game.session.profile(game);
        }
        if (game.fields.Count == 0)
        {
            return;
        }
        game.rigs[0].As<VehicleRig>().paint(v[8].AsInt32());
        game.rigs[0].As<VehicleRig>().graphics(v[8].AsInt32());
        game.rigs[0].As<VehicleRig>().frame.Position = game.rigs[0].As<VehicleRig>().frame.Position with { Y = (float)(-m.com) };
        if (car == 6)
        {
            assets.expedition(game.rigs[0].As<VehicleRig>());
        }
        game.rigs[0].As<VehicleRig>().sync();
        game.fields[0].As<GroundMesh>().sync(m.p);
        game.cameras[0].As<ChaseCamera>().initialized = false;
        game.cameras[0].As<ChaseCamera>().portrait(0.0);
        game.look_inputs[0] = new GArray { Vector2.Zero, false };
        if (!(game.motors[0].As<EngineSound>().players.Count == 0))
        {
            game.motors[0].As<EngineSound>().set_frozen(screen != 0);
        }
        style = new RaceRun();
        stats.ResetSpeed();
    }

    public void restore(string path)
    {
        if (profile.Restore(path))
        {
            circuit.best = profile.Record;
        }
    }

    public bool save()
    {
        return profile.Save(circuit.best);
    }

    public void edit(int delta)
    {
        profile.Edit(row, delta);
        install();
        if (activity == MX)
        {
            visit(MX);
        }
    }

    public void visit(int k)
    {
        if (game.session.playing)
        {
            ((RoomRide)game.session).unhook(game);
            ((RoomRide)game.session).discontinuity(game);
        }
        game.replay.discontinuity();
        activity = k;
        route.outside = new GArray { 1, 2, 3, 4, 5, MX }.Contains(k);
        route.sprint = false;
        route.tagging = false;
        route.clean = false;
        route.progress = 0.0;
        route.cooldown = 0.0;
        style = new RaceRun();
        stats.ResetSpeed();
        assets.ring.Visible = k == 5;
        if (k == 0 || k == 6)
        {
            if (k == 6)
            {
                activity = -1;
            }
            CopperRun.drop(route, game, k == 0 ? 3 : 0);
            return;
        }
        if (k == MX)
        {
            Vector2 grid = BasinMx.grid(2);
            game.clear_fall(0);
            game.riders[0].As<Machine>().spawn(grid);
            game.cameras[0].As<ChaseCamera>().initialized = false;
            circuit.Reset(grid);
            return;
        }
        Vector2 p = k == 5 ? ORIGIN : Parks.SITES[new GArray { 0, 1, 0, 2, 5 }[k].AsInt32()].AsVector2();
        game.clear_fall(0);
        game.riders[0].As<Machine>().spawn(p);
        game.cameras[0].As<ChaseCamera>().initialized = false;
        if (k == 5)
        {
            reset_tag();
        }
    }

    public void reset_tag()
    {
        stats.ResetTag(route, ORIGIN, (float)RADIUS);
    }

    public void tag_step(double dt, Vector2 p, Vector2 vel, double y)
    {
        stats.Tag(route, dt, p, vel, y);
    }

    public void step(double dt)
    {
        Machine m = game.riders[0].As<Machine>();
        stats.Measure(m.physics, style, dt);
        if (activity == MX && !circuit.done && !m.parked)
        {
            if (circuit.Advance(new Vector2(m.p.X, m.p.Z), dt, m.disabled <= 0.0) && circuit.done)
            {
                dirty = true;
                save();
            }
        }
        if (activity == 5)
        {
            Vector2 p = new Vector2(m.p.X, m.p.Z);
            if (p.DistanceTo(ORIGIN) > RADIUS)
            {
                Vector2 n = (p - ORIGIN).Normalized();
                Vector2 q = ORIGIN + n * (float)(RADIUS - .7);
                m.spawn(q, Math.Atan2(-n.X, -n.Y));
                route.notice = "Out of bounds   /   Turned around";
                route.cooldown = 1.4;
                p = q;
            }
            tag_step(dt, p, new Vector2(m.v.X, m.v.Z), m.p.Y - m.sand.@base(p.X, p.Y));
        }
    }
}
