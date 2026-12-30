#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using FileAccess = Godot.FileAccess;
using System.Globalization;
using Slipcrest.Gameplay;
using Slipcrest.Rendering.Terrain;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class RideEvents : Node3D
{
    public const int FREE = 0;
    public const int SPRINT = 1;
    public const int CLIMB = 2;
    public const int STYLE = 3;
    public const int FOLLOW = 4;
    public const int BUILD = 5;
    public const int CUSTOM = 6;
    public const int DRAG = 7;
    public const int HERON = 8;
    public static readonly GArray NAMES = new GArray
    {
        "Free ride",
        "Valley sprint",
        "Hill climb",
        "Freestyle",
        "Follow the leader",
        "Build a course",
        "Custom race",
        "Half-mile drag",
        "Heron Fork"
    };
    public static readonly GArray HELP = new GArray
    {
        "Choose a drop zone and explore together. Both riders share the same sand.",
        "Race through five gates in Launch Valley. Beat your best ghost.",
        "Climb Wall Run in 30 seconds. Reach the crest first or gain the most height.",
        "Score for 60 seconds. Drift, hold a wheelie or land a trick.",
        "P1 lays a trail. P2 has 15 seconds after the last flag to follow it in order.",
        "Drive your line. P1 drops gates with D-pad right or F, then pauses to save.",
        "Race through your saved gates in order. Change the route in Build a course.",
        "Go flat out on the Salt Flats. Compare 0–60, finish time and trap speed.",
        "Pick blue for two water crossings or orange for the dry bank. Stay on your line to the checker."
    };
    public const double TRACE_HZ = 12.0;
    public const double LIMIT = 180.0;
    public const int FLAGS = 10;
    public RaceSession race = new RaceSession();
    public int kind = FREE;
    public double clock
    {
        get => race.Clock;
    }
    public double countdown = 0.0;
    public double limit = 0.0;
    public Vector2 origin = Vector2.Zero;
    public double direction = 0.0;
    public Vector2[] course = Array.Empty<Vector2>();
    public GDict worlds = new GDict();
    public GDict records = new GDict();
    public int credits = 0;
    public GArray gates = new GArray();
    public HeronFlags ForkFlags { get; private set; }
    public GArray run = new GArray();
    public bool ended
    {
        get => race.Ended;
    }
    public string message = "";
    public string record_id = "";
    public bool fresh_best
    {
        get => race.FreshBest;
    }
    public Node3D ghost;
    public StandardMaterial3D glass = new StandardMaterial3D();
    public GArray ghost_samples = new GArray();
    public int last_score = 0;
    public bool visible_ghost = true;
    public double width = 10.0;
    public int race_seed = 0;

    public void restore(ConfigFile cfg)
    {
        credits = Math.Max(0, cfg.GetValue("playground", "credits", 0).AsInt32());
        Variant routes = cfg.GetValue("playground", "routes", new GDict());
        if (routes.VariantType == Variant.Type.Dictionary)
        {
            var saved = routes.AsGodotDictionary();
            foreach (Variant key in saved.Keys)
            {
                Variant route = saved[key];
                if (route.VariantType != Variant.Type.PackedVector2Array) continue;
                var path = route.AsVector2Array();
                if (path.Length is < 3 or > 25) continue;
                bool valid = true;
                for (int j = 0; j < path.Length; j++)
                {
                    if (!path[j].IsFinite() || (j > 0 && path[j].DistanceTo(path[j - 1]) < 14.95))
                    {
                        valid = false;
                        break;
                    }
                }
                if (valid) worlds[key] = route;
            }
        }
        Variant stats = cfg.GetValue("playground", "records", new GDict());
        if (stats.VariantType == Variant.Type.Dictionary)
        {
            records = stats.AsGodotDictionary();
        }
        visible_ghost = cfg.GetValue("playground", "ghost", true).AsBool();
    }

    public void store(ConfigFile cfg)
    {
        cfg.SetValue("playground", "credits", credits);
        cfg.SetValue("playground", "records", records);
        cfg.SetValue("playground", "routes", worlds);
        cfg.SetValue("playground", "ghost", visible_ghost);
    }

    public static bool FixedCourse(int mode) => mode is SPRINT or CLIMB or CUSTOM or DRAG or HERON;

    public bool is_race()
    {
        return FixedCourse(kind);
    }

    public bool timed()
    {
        return kind is not (FREE or BUILD);
    }

    public void stop()
    {
        foreach (Variant gateValue in gates)
        {
            Node3D gate = gateValue.As<Node3D>();
            gate.Free();
        }
        gates.Clear();
        ForkFlags = null;
        if (ghost != null)
        {
            ghost.Free();
        }
        ghost = null;
        ghost_samples.Clear();
        run.Clear();
        kind = FREE;
        course = [];
        countdown = 0.0;
        race = new RaceSession();
    }

    // Times and ghost transforms are specific to a terrain revision. Keep the
    // earlier entries intact, including the unchanged Salt Flats record.
    public static string record_key(int mode)
    {
        if (mode == HERON) return "8-wash2";
        // Only user-built routes can cross the reshaped open dunes.
        if (mode == CUSTOM)
        {
            return mode.ToString() + "-r5";
        }
        return mode.ToString() + (new GArray { SPRINT, CLIMB }.Contains(mode) ? "-r3" : "");
    }

    public void prepare(int mode, Vector2 pos, double yaw, Sand world, int count)
    {
        stop();
        race_seed = world.world_seed;
        kind = mode;
        origin = pos;
        direction = yaw;
        width = 11.0;
        message = "";
        last_score = 0;
        limit = 0.0;
        if (kind == FREE)
        {
            return;
        }
        if (kind == SPRINT)
        {
            origin = Vector2.Zero;
            direction = 0.0;
            width = 14.0;
            limit = 90.0;
            foreach (Vector2 p in new Vector2[] { new Vector2(0, 58), new Vector2(0, 135), new Vector2(-2, 210), new Vector2(-5, 312), new Vector2(-9, 425) })
            {
                Append(ref course, p);
            }
        }
        else if (kind == HERON)
        {
            origin = HeronRun.Start;
            direction = 0;
            width = HeronRun.Width(0);
            limit = 75;
            course = HeronRun.MainLine();
        }
        else if (kind == DRAG)
        {
            origin = Parks.SITES[5].AsVector2();
            direction = 0.0;
            width = 16.0;
            limit = 60.0;
            foreach (double z in new double[] { 201.168, 402.336, 603.504, 804.672 })
            {
                Append(ref course, origin + new Vector2(0, (float)z));
            }
        }
        else if (kind == CLIMB)
        {
            origin = Parks.SITES[0].AsVector2();
            direction = 0.0;
            width = 16.0;
            limit = 30.0;
            foreach (double z in new double[] { 34.0, 72.0, 108.0 })
            {
                Append(ref course, origin + new Vector2(0.0f, (float)z));
            }
        }
        else if (kind == CUSTOM)
        {
            limit = 180.0;
            Vector2[] saved = worlds[race_seed].AsVector2Array();
            origin = saved[0];
            course = saved[1..];
            Vector2 along = course[0] - origin;
            direction = Math.Atan2(along.X, along.Y);
        }
        else if (kind == STYLE)
        {
            limit = 60.0;
        }
        else if (kind == FOLLOW)
        {
            width = 14.0;
            limit = 90.0;
        }
        else if (kind == BUILD)
        {
            width = 11.0;
        }
        countdown = timed() ? 3.0 : 0.0;
        record_id = record_key(kind);
        if (kind == CUSTOM)
        {
            // Use the on-disk route identity, including its start.
            int[] points = Array.Empty<int>();
            foreach (Vector2 point in worlds[race_seed].AsVector2Array())
            {
                Append(ref points, (int)Math.Round((double)(point.X * 10.0), MidpointRounding.AwayFromZero));
                Append(ref points, (int)Math.Round((double)(point.Y * 10.0), MidpointRounding.AwayFromZero));
            }
            record_id += string.Format(CultureInfo.InvariantCulture, "_{0}_{1}", race_seed, (long)GD.Hash(points));
        }
        race.Prepare(kind, origin, world.height(origin.X, origin.Y), width, limit, course, count, record_id, records);
        for (int i = 0; i < count; i++)
        {
            run.Add(race.Rider(i));
        }
        if (kind == HERON) MarkFork(world);
        else
            for (int i = 0; i < course.Length; i++)
                add_gate(i, world, i == course.Length - 1);
    }

    public string place(Vector2 point, Sand world)
    {
        if (course.Length >= 24)
        {
            return "24 gate limit   •   Pause to save";
        }
        Vector2 previous = course.Length != 0 ? course[course.Length - 1] : origin;
        if (point.DistanceTo(previous) < 15.0)
        {
            return "Leave 50 ft between gates";
        }
        Append(ref course, point);
        add_gate(course.Length - 1, world, false);
        return string.Format(CultureInfo.InvariantCulture, "Gate {0:D2} placed", course.Length);
    }

    public string undo()
    {
        if (course.Length == 0)
        {
            return "Ride out and place the first gate";
        }
        Array.Resize(ref course, course.Length - 1);
        if (gates.Count != 0)
        {
            PopAt(gates, gates.Count - 1).As<Node3D>().Free();
        }
        return "Last gate removed";
    }

    public bool save_course()
    {
        if (course.Length < 2)
        {
            return false;
        }
        Vector2[] route = new Vector2[] { origin };
        AppendRange(ref route, course);
        worlds[race_seed] = route;
        return true;
    }

    public Vector2 heading(int k)
    {
        if (kind == HERON) return Vector2.Down;
        Vector2 from = k == 0 ? origin : course[k - 1];
        return from.DirectionTo(course[k]);
    }

    public void MarkFork(Sand world)
    {
        if (DisplayServer.GetName() == "headless") return;
        ForkFlags = new HeronFlags();
        ForkFlags.Build(world.soil);
        gates.Add(ForkFlags);
        AddChild(ForkFlags);
    }

    public void ForkWind(Vector4 flow, bool fullMotion)
    {
        ForkFlags?.WindAt(flow, fullMotion);
    }

    public void add_gate(int k, Sand world, bool finish)
    {
        if (DisplayServer.GetName() == "headless")
        {
            return;
        }
        Node3D group = new Node3D();
        AddChild(group);
        gates.Add(group);
        Vector2 forward = heading(k);
        Vector2 across = forward.Orthogonal();
        foreach (double side in new double[] { -1.0, 1.0 })
        {
            Vector2 spot = course[k] + across * (float)width * (float)side;
            Node3D stake = new Node3D();
            group.AddChild(stake);
            stake.Position = new Vector3(spot.X, (float)(world.height(spot.X, spot.Y) - .4), spot.Y);
            stake.Rotation = stake.Rotation with { Y = (float)Math.Atan2(forward.X, forward.Y) };
            Color paint = finish ? new Color("fff0bf") : new Color("ff541b");
            if (kind == FOLLOW && !finish)
            {
                paint = new Color("33ccff");
            }
            Color metal = new Color("212633");
            part(stake, new Vector3(0, 2.9f, 0), new Vector3(.095f, 5.8f, .095f), metal);
            part(stake, new Vector3(0, 1.12f, 0), new Vector3(.19f, 1.68f, .19f), paint);
            // Tall double-sided fabric pylons leave the flight path open.
            part(stake, new Vector3(0, 4.42f, 0), new Vector3(.93f, 3.4f, .07f), paint);
            for (int j = 0; j < 3; j++)
            {
                foreach (double dx in new double[] { -1.0, 1.0 })
                {
                    Node3D band = part(stake, new Vector3((float)(dx * .197), (float)(3.4 + j * .67), 0), new Vector3(.54f, .17f, .08f), metal);
                    band.Rotation = band.Rotation with { Z = (float)(-dx * .68) };
                }
            }
            part(stake, new Vector3(0, 5.94f, 0), new Vector3(.96f, .11f, .08f), metal);
            if (finish)
            {
                for (int a = 0; a < 4; a++)
                {
                    for (int b = 0; b < 4; b++)
                    {
                        if ((a + b) % 2 != 0)
                        {
                            part(stake, new Vector3((float)((a - 1.5) * .23), (float)(5.98 + b * .23), 0), new Vector3(.231f, .231f, .09f), metal);
                        }
                    }
                }
                part(stake, new Vector3(0, 6.32f, 0), new Vector3(.92f, .92f, .07f), paint);
            }
        }
    }

    public Node3D part(Node3D parent, Vector3 p, Vector3 size, Color color)
    {
        MeshInstance3D node = new MeshInstance3D();
        BoxMesh mesh = new BoxMesh();
        mesh.Size = size;
        node.Mesh = mesh;
        StandardMaterial3D mat = new StandardMaterial3D();
        mat.AlbedoColor = color;
        mat.EmissionEnabled = true;
        mat.Emission = color;
        mat.EmissionEnergyMultiplier = .38f;
        mat.DistanceFadeMode = BaseMaterial3D.DistanceFadeModeEnum.ObjectDither;
        mat.DistanceFadeMinDistance = 2.0f;
        mat.DistanceFadeMaxDistance = 4.0f;
        mesh.Material = mat;
        node.Position = p;
        parent.AddChild(node);
        return node;
    }

    public bool crossed(int k, Vector2 a, Vector2 b)
    {
        return RaceSession.Crossed(course[k], heading(k), kind == HERON ? HeronRun.Width(k) : width, a, b);
    }

    public void recover(int i, Vector2 where)
    {
        if (timed() && !ended)
        {
            run[i].As<RaceRun>().Recover(where, is_race());
        }
    }

    public void style(RaceRun r, Machine m, double dt)
    {
        r.Style(m.physics, dt);
    }

    public bool tick(double dt, GArray riders, Sand world, string profile)
    {
        if (!timed() || ended)
        {
            return false;
        }
        bool done = race.Tick(dt, riders[0].As<Machine>().physics, riders.Count == 2 ? riders[1].As<Machine>().physics : null, world.soil);
        limit = race.Limit;
        if (kind == FOLLOW && course.Length < race.GateCount)
        {
            Append(ref course, race.LastGate);
            add_gate(course.Length - 1, world, course.Length == FLAGS);
        }
        if (!string.IsNullOrEmpty(profile) && race.HasGhost)
        {
            race.SaveGhost(ghost_path(profile));
        }
        if (done)
        {
            message = race.Message;
            last_score = race.Reward;
            credits += last_score;
        }
        return done;
    }

    public string ghost_path(string profile)
    {
        string key = record_key(kind) + (kind == CUSTOM ? "-" + race_seed.ToString() : "");
        return System.IO.Path.ChangeExtension(profile, null) + "-ghost-" + key + ".dat";
    }

    public void load_ghost(string profile, Sand world)
    {
        if (string.IsNullOrEmpty(profile) || !visible_ghost || !is_race() || run.Count != 1)
        {
            return;
        }
        string path = ghost_path(profile);
        if (!FileAccess.FileExists(path))
        {
            return;
        }
        using var file = FileAccess.Open(path, FileAccess.ModeFlags.Read);
        if (file == null || file.GetLength() > 256000)
        {
            return;
        }
        Variant data = file.GetVar();
        if (data.VariantType != Variant.Type.Array) return;
        var record = data.AsGodotArray();
        if (record.Count != 3 || record[0].AsString() != record_id ||
            record[1].VariantType != Variant.Type.Int || record[1].AsInt64() is < 0 or >= 6 ||
            record[2].VariantType != Variant.Type.Array) return;
        var poses = record[2].AsGodotArray();
        if (poses.Count < 2 || poses.Count > (int)(LIMIT * TRACE_HZ) + 2) return;
        foreach (Variant pose in poses)
        {
            if (pose.VariantType != Variant.Type.Transform3D || !pose.AsTransform3D().IsFinite()) return;
        }
        ghost_samples = poses.Duplicate();
        if (DisplayServer.GetName() == "headless")
        {
            return;
        }
        Machine machine = new Machine(world, record[1].AsInt32());
        machine.spawn(origin, direction);
        VehicleRig rig = new VehicleRig { Ghost = true };
        ghost = rig;
        AddChild(ghost);
        rig.setup(machine, false);
        rig.sync();
        glass.Transparency = BaseMaterial3D.TransparencyEnum.Alpha;
        glass.ShadingMode = BaseMaterial3D.ShadingModeEnum.Unshaded;
        glass.AlbedoColor = new Color(.15f, .91f, 1.0f, .088f);
        foreach (MeshInstance3D mesh in ghost.FindChildren("*", "MeshInstance3D", true, false))
        {
            // Replace the per-surface finish so teardown never exposes stale
            // layer overrides while removing the transparent vehicle.
            for (int k = 0; k < mesh.Mesh.GetSurfaceCount(); k++)
            {
                mesh.SetSurfaceOverrideMaterial(k, glass);
            }
            mesh.CastShadow = GeometryInstance3D.ShadowCastingSetting.Off;
        }
        ghost.Visible = false;
    }

    public void sync(Vector3 position_now)
    {
        if (ghost != null)
        {
            double n = clock * TRACE_HZ;
            int k = (int)Math.Floor((double)n);
            ghost.Visible = !ended && k + 1 < ghost_samples.Count && ghost_samples[k].As<Transform3D>().Origin.DistanceSquaredTo(position_now) > 6.0;
            if (ghost.Visible)
            {
                ghost.Transform = ghost_samples[k].As<Transform3D>().InterpolateWith(ghost_samples[k + 1].As<Transform3D>(), (float)(n - k));
            }
        }
    }
}
