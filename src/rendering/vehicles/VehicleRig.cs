#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using Slipcrest.Rendering.Vehicles;
using Slipcrest.Simulation.Vehicles;

namespace Slipcrest.Runtime;

public partial class VehicleRig : Node3D
{
    public static readonly PackedScene BIKE = GD.Load<PackedScene>("res://assets/rides/mx450.glb");
    public static readonly GArray MX_TRIM = new GArray
    {
        "Skins",
        "MXplate",
        "MXtank",
        "MXnose",
        "MXwing",
        "MXtail",
        "MXfork",
        "MXgrip",
        "Baffle",
        "Carbon",
        "Vinyl",
        "Titanium",
        "Cast",
        "Magnesium",
        "Guide"
    };
    public static readonly PackedScene ATV = GD.Load<PackedScene>("res://assets/rides/quad.glb");
    public static readonly PackedScene PILOT = GD.Load<PackedScene>("res://assets/rides/pilot.glb");
    public static readonly PackedScene SPORT = GD.Load<PackedScene>("res://assets/rides/motorsport.glb");
    public static readonly PackedScene HEAVY = GD.Load<PackedScene>("res://assets/rides/heavy.glb");
    public static readonly PackedScene DRIVE = GD.Load<PackedScene>("res://assets/rides/running_gear.glb");
    public static readonly PackedScene DETAIL = GD.Load<PackedScene>("res://assets/rides/hardware.glb");
    public static readonly GArray DETAILS = new GArray { "MxPower", "AtvKit", "RailKit", "TwinKit", "TurboKit", "TruckKit" };
    public static readonly PackedScene KIT = GD.Load<PackedScene>("res://assets/rides/equipment.glb");
    public static readonly Texture2D SAND = GD.Load<Texture2D>("res://assets/sand/grain.jpg");
    public Node3D frame;
    public Node3D pilot;
    public Node3D bar;
    public Transform3D handle_rest;
    public GArray tires = new GArray();
    public GArray forks = new GArray();
    public GDict joints = new GDict();
    public GArray grip_targets = new GArray();
    public GArray pistons = new GArray();
    public Machine vehicle;
    public bool showroom = false;
    internal bool Ghost { get; init; }
    public double test_travel = 0.0;
    public double grip_error
    {
        get => stance.GripError;
    }
    public double peg_error
    {
        get => stance.PegError;
    }
    public RiderStance stance = new RiderStance();
    // Each part is stored once in the GLB. Per-rig instances share the imported mesh
    // and a finish, but wheel rotation and the position of every joint are local.
    public GArray links = new GArray();
    public GDict finishes = new GDict();
    public GArray needles = new GArray();
    public Node3D clamp_tubes;
    public Node3D slider_tubes;
    public Node3D monoshock;
    public GArray casings = new GArray();
    // Visual travel and carcass response are local to this rig. Never feed a
    // rendered pose back into tyre forces, replay state or multiplayer snapshots.
    public RunningGear gear = new RunningGear();
    public float[] hub_travel
    {
        get => gear.Travel;
    }
    public GArray calipers = new GArray();
    public GArray chain = new GArray();
    public Node3D chain_wrap;
    public GDict outfit = new GDict();
    // Stock uses the authored finish, then Ember, Glacier, Volt, Graphite.
    public static readonly GArray PAINTS = new GArray { Colors.Transparent, new Color("ff4016"), new Color("c2edff"), new Color("c5ee19"), new Color("414859") };
    public static readonly GArray RIMS = new GArray { Colors.Transparent, new Color("22232a"), new Color("c78544"), new Color("f7f5e7") };
    public static readonly GArray BODY_TAG = new GArray { "Skins", "", "amber", "lagoon", "scarlet", "cobalt" };
    public static readonly GArray PROJECTORS = new GArray
    {
        new Vector3(0.0f, 1.18f, 1.08f),
        new Vector3(0.0f, .84f, 1.11f),
        new Vector3(0.0f, 1.07f, 1.42f),
        new Vector3(0.0f, .78f, .994f),
        new Vector3(0.0f, 1.16f, 1.692f),
        new Vector3(0.0f, 1.1f, 2.43f)
    };
    public Vector3 cab_shift = Vector3.Zero;
    public GDict body_finishes = new GDict();
    public GDict rim_finishes = new GDict();
    public GArray skins = new GArray();
    public GArray beams = new GArray();
    public OmniLight3D tail;
    public bool light_state = false;
    public bool brake_state = false;
    public int dirt_step = 0;
    private static readonly StringName Buildup = "buildup", Coat = "grime", Tide = "tide", Hub = "hub", Skylight = "skylight";
    private double _skylight = 1;
    private float _shade = 1;
    private static readonly StringName[] Rest = ["rest_x", "rest_y", "rest_z"];
    private static readonly Texture2D MUD = GD.Load<Texture2D>("res://assets/rides/mud.png");
    private readonly List<ShaderMaterial> _dustSurfaces = new();
    private Vector4 _coat;
    private float _tide;
    // The GLBs group many independent leaf meshes. Keep immutable mesh
    // resources and rest transforms only. Each ride owns its own materials,
    // nodes and moving parts, including split-screen twins.
    public static GDict libraries = new GDict();

    public static GDict catalog(PackedScene scene)
    {
        if (libraries.ContainsKey(scene))
        {
            return libraries[scene].AsGodotDictionary();
        }
        Node3D root = scene.Instantiate<Node3D>();
        GDict sources = new GDict();
        foreach (MeshInstance3D child in root.FindChildren("*", "MeshInstance3D", true, false))
        {
            sources[child.Name.ToString()] = new GArray { child.Mesh, child.Transform, (int)child.CastShadow };
        }
        root.Free();
        libraries[scene] = sources;
        return sources;
    }

    public Node3D part_from(GDict kit, string label, Node3D mount) => part_from(kit, label, mount, false);
    public Node3D part_from(GDict kit, string label, Node3D mount, bool wheel)
    {
        GArray spec = kit[label].AsGodotArray();
        MeshInstance3D part = new MeshInstance3D();
        part.Name = label;
        part.Mesh = spec[0].As<Mesh>();
        part.Transform = spec[1].As<Transform3D>();
        part.CastShadow = (GeometryInstance3D.ShadowCastingSetting)spec[2].AsInt32();
        if (label is "CasingStamp" or "VentedRotor" or "Damper" or "BrakeSaddle" or "HalfShaft" or "Upright" or "Link" or "Coil")
        {
            // Fine hub hardware is already inside the wheel silhouette.
            part.CastShadow = GeometryInstance3D.ShadowCastingSetting.Off;
            part.VisibilityRangeEnd = (float)(wheel ? 52.0 : 38.0);
            part.VisibilityRangeEndMargin = 3.0f;
        }
        if (!Ghost) VehicleShadows.Mount(part);
        mount.AddChild(part);
        for (int i = 0; i < part.Mesh.GetSurfaceCount(); i++)
        {
            StandardMaterial3D source = (StandardMaterial3D)part.Mesh.SurfaceGetMaterial(i);
            string tag = source.ResourceName;
            bool dash = label is "Cluster" or "Needle" or "RailWheel";
            string key = tag + (wheel ? "_tire" : (dash ? "_dash" : ""));
            if (!finishes.ContainsKey(key))
            {
                ShaderMaterial coat = new ShaderMaterial();
                Color tint = source.AlbedoColor;
                int trim = vehicle.kind == Machine.MX && !wheel ? MX_TRIM.IndexOf(tag) : -1;
                bool printed = tag is "PrintTwin" or "PrintRail" or "PrintAtv";
                bool body = (printed || tag == BODY_TAG[vehicle.kind].AsString() || tag.StartsWith("MX")) && !dash;
                if (trim >= 0)
                {
                    coat.Shader = GD.Load<Shader>("res://shaders/mx_finish.gdshader");
                    coat.SetShaderParameter("trim", trim);
                    coat.SetShaderParameter("ink", GD.Load<Texture2D>("res://assets/rides/mx_print.png"));
                }
                else if (tag == "heavy_print")
                {
                    coat.Shader = GD.Load<Shader>("res://shaders/heavy_print.gdshader");
                    coat.SetShaderParameter("ink", GD.Load<Texture2D>("res://assets/rides/heavy_print.png"));
                }
                else
                {
                    coat.Shader = GD.Load<Shader>("res://shaders/motorsport.gdshader");
                    if (printed)
                    {
                        coat.SetShaderParameter("printed", true);
                        coat.SetShaderParameter("ink", GD.Load<Texture2D>("res://assets/rides/sport_print.png"));
                    }
                    if (tag == "copper")
                    {
                        // Aged exhaust tubing retains a warmer, duller oxide layer.
                        tint = tint.Lerp(new Color("8d8475"), .64f);
                    }
                    coat.SetShaderParameter("lamp", source.EmissionEnabled ? source.EmissionEnergyMultiplier : 0.0);
                    coat.SetShaderParameter("tire", wheel);
                    coat.SetShaderParameter("rubber", (tag is "rubber" or "rib" or "Dirt") && wheel);
                    coat.SetShaderParameter("relief", tag == "woven" && wheel);
                    coat.SetShaderParameter("fabric", !wheel && (tag is "woven" or "canvas"));
                    coat.SetShaderParameter("paint", body || (tag is "cowl" or "ceramic" or "amber" or "lagoon" or "ink" or "cherry" or "carbon"));
                    if (key == "led")
                    {
                        coat.SetShaderParameter("lamp", .36);
                    }
                }
                coat.SetShaderParameter("finish", tint);
                coat.SetShaderParameter("grit", SAND);
                coat.SetShaderParameter("metal", source.Metallic);
                coat.SetShaderParameter("gloss", 1.0 - source.Roughness);
                if (body)
                {
                    body_finishes[coat] = source.AlbedoColor;
                }
                if (wheel && (vehicle.kind == Machine.MX ? tag == "Rim" : (tag is "gold" or "wire")))
                {
                    rim_finishes[coat] = source.AlbedoColor;
                }
                finishes[key] = coat;
                Expose(coat, dash ? .2 : 1);
            }
            part.SetSurfaceOverrideMaterial(i, finishes[key].As<ShaderMaterial>());
        }
        return part;
    }

    public void setup(Machine m, bool second)
    {
        vehicle = m;
        GDict kit = catalog(SPORT);
        GDict details = catalog(DETAIL);
        bool rail = m.kind == Machine.RAIL;
        bool twin = m.kind == Machine.TWIN;
        bool modular = m.caged() || twin;
        GDict mx = m.kind == Machine.MX ? catalog(BIKE) : new GDict();
        frame = m.kind == Machine.UTILITY ? ATV.Instantiate<Node3D>() : new Node3D();
        AddChild(frame);
        frame.Position = frame.Position with { Y = (float)(-m.com) };
        foreach (MeshInstance3D part in frame.FindChildren("*", "MeshInstance3D", true, false))
        {
            if (!Ghost) VehicleShadows.Mount(part);
            for (int k = 0; k < part.Mesh.GetSurfaceCount(); k++)
            {
                StandardMaterial3D source = (StandardMaterial3D)part.Mesh.SurfaceGetMaterial(k);
                if (source.AlbedoTexture != null && source.NormalTexture != null)
                {
                    ShaderMaterial skin = new ShaderMaterial();
                    skin.Shader = GD.Load<Shader>("res://shaders/shell.gdshader");
                    skin.SetShaderParameter("paint", source.AlbedoTexture);
                    skin.SetShaderParameter("details", source.NormalTexture);
                    skin.SetShaderParameter("finish", source.RoughnessTexture);
                    skin.SetShaderParameter("rest", frame.GlobalTransform.AffineInverse() * part.GlobalTransform);
                    skin.SetShaderParameter("dust", SAND);
                    part.SetSurfaceOverrideMaterial(k, skin);
                    skins.Add(skin);
                    Expose(skin, 1);
                }
            }
        }
        pilot = PILOT.Instantiate<Node3D>();
        frame.AddChild(pilot);
        foreach (MeshInstance3D part in pilot.GetChildren())
        {
            joints[part.Name.ToString()] = part;
            if (!(part is MeshInstance3D))
            {
                continue;
            }
            if (!Ghost) VehicleShadows.Mount(part);
            for (int k = 0; k < part.Mesh.GetSurfaceCount(); k++)
            {
                ShaderMaterial surface = _rider_material(part.Name, (StandardMaterial3D)part.Mesh.SurfaceGetMaterial(k), second);
                part.SetSurfaceOverrideMaterial(k, surface);
            }
        }
        part_from(mx.Count != 0 ? mx : details, DETAILS[m.kind].AsString(), frame);
        GDict heavy = catalog(HEAVY);
        if (modular)
        {
            if (rail || twin)
            {
                part_from(kit, rail ? "Rail" : "Twin", frame);
                part_from(kit, rail ? "RailCarrier" : "TwinCarrier", frame);
            }
            else if (m.kind == Machine.UTV)
            {
                cab_shift = new Vector3(.342f, .23f, 0.0f);
                part_from(heavy, "UTV", frame);
            }
            else if (m.kind == Machine.TRUCK)
            {
                cab_shift = new Vector3(.38f, .375f, .09f);
                part_from(heavy, "Truck", frame);
                Node3D spare = new Node3D();
                frame.AddChild(spare);
                spare.Position = new Vector3(0.0f, 1.256f, -1.674f);
                spare.Basis = new Basis(Vector3.Right, .125f) * new Basis(Vector3.Back, (float)(Math.PI * .5));
                Tire rear = m.wheels[m.wheels.Count - 1].As<Tire>();
                part_from(details, "CasingStamp", spare, true).Scale = new Vector3((float)rear.width, (float)rear.radius, (float)rear.radius);
                foreach (string name_part in new string[] { "Balloon", new GArray { "Trail", "Scoop", "Hardpack" }[m.tire].AsString(), "BeadHub" })
                {
                    Node3D wheel = part_from(kit, name_part, spare, true);
                    wheel.Scale = new Vector3((float)rear.width, (float)rear.radius, (float)rear.radius);
                }
            }
            bar = part_from(kit, twin ? "TwinBars" : "RailWheel", frame);
            if (m.caged())
            {
                bar.Position += cab_shift;
                Node3D cluster = part_from(kit, "Cluster", frame);
                cluster.Position = new Vector3(0.0f, 1.075f, .394f) + cab_shift;
                cluster.Rotation = cluster.Rotation with { X = .51f };
                foreach (int sign_x in new int[] { 1, -1 })
                {
                    Node3D needle = part_from(kit, "Needle", cluster);
                    needle.Position = new Vector3((float)(.092 * sign_x), 0.0f, -.016f);
                    needles.Add(needle);
                }
            }
        }
        else if (mx.Count != 0)
        {
            part_from(mx, "Bodywork", frame);
            bar = new Node3D();
            bar.Name = "fork";
            frame.AddChild(bar);
            bar.Transform = new Transform3D(new Basis(Vector3.Right, (float)Mathf.DegToRad(-27.0)), new Vector3(0.0f, 1.075f, .332374f));
            part_from(mx, "Steering", frame).Reparent(bar, true);
            clamp_tubes = part_from(mx, "Clamp", bar);
            slider_tubes = part_from(mx, "Sliders", bar);
            monoshock = part_from(mx, "Monoshock", frame);
        }
        else
        {
            bar = (Node3D)frame.FindChild("handlebar", true, false);
            GDict parts = catalog(KIT);
            foreach (string label in new string[] { "ATVHardware", "ATVPack" })
            {
                part_from(parts, label, frame);
            }
            part_from(heavy, "QuadLamps", frame);
            part_from(kit, "Utility", frame);
        }
        handle_rest = bar.Transform;
        foreach (int s in new int[] { 1, -1 })
        {
            Vector3 pt = m.quad ? new Vector3((float)(.378 * s), 1.117f, .255f) : new Vector3((float)(.369 * s), 1.208f, .266f);
            if (m.caged())
            {
                pt = new Vector3((float)(.161 * s), .949f, .234f) + cab_shift;
            }
            else if (twin)
            {
                pt = new Vector3((float)(.363 * s), 1.034f, .258f);
            }
            grip_targets.Add(handle_rest.AffineInverse() * pt);
        }
        stance.Bind(pilot, joints, handle_rest.Basis, grip_targets[0].AsVector3(), grip_targets[1].AsVector3(), cab_shift);
        for (int i = 0; i < m.wheels.Count; i++)
        {
            Tire w = m.wheels[i].As<Tire>();
            string key = m.quad ? new GArray { "FL", "FR", "RL", "RR" }[i].AsString() : new GArray { "F", "R" }[i].AsString();
            Node3D mount = frame;
            if (m.quad && w.front)
            {
                if (modular)
                {
                    mount = new Node3D();
                    frame.AddChild(mount);
                    mount.Position = w.anchor + Vector3.Up * (float)m.com;
                }
                else
                {
                    mount = (Node3D)frame.FindChild("steer_" + key, true, false);
                }
                forks.Add(mount);
            }
            if (!m.quad && w.front)
            {
                mount = bar;
            }
            Node3D axle = default;
            if (modular || mx.Count != 0)
            {
                axle = new Node3D();
                mount.AddChild(axle);
                axle.Name = "wheel_" + key;
                if (mx.Count != 0)
                {
                    axle.Transform = new Transform3D(Basis.Identity, w.anchor + Vector3.Up * (float)m.com);
                    if (w.front)
                    {
                        axle.Transform = handle_rest.AffineInverse() * axle.Transform;
                    }
                }
            }
            else
            {
                // Retain the utility quad's steering transforms.
                axle = (Node3D)frame.FindChild("wheel_" + key, true, false);
            }
            tires.Add(new GArray { axle, axle.Basis });
            Vector3 tire_scale = new Vector3((float)w.width, (float)w.radius, (float)w.radius);
            string cover = m.quad ? "Balloon" : "MXcasing";
            string tread = new GArray { "Trail", w.front ? "Ribbed" : "Scoop", "Hardpack" }[m.tire].AsString();
            if (mx.Count != 0 && m.tire != 1)
            {
                tread = m.tire == 0 ? "Enduro" : "Packed";
            }
            GArray rubber = new GArray();
            foreach (string name_part in new string[] { cover, tread, m.quad ? "BeadHub" : "MXspokes" })
            {
                GDict library = mx.Count != 0 && !(name_part is "Ribbed" or "Scoop") ? mx : kit;
                Node3D wheel_mesh = part_from(library, name_part, axle, true);
                wheel_mesh.Scale = tire_scale;
                if (name_part == "Scoop")
                {
                    double proud = 1.0 + (m.paddle - 1.0) * .14;
                    wheel_mesh.Scale *= new Vector3(1.0f, (float)proud, (float)proud);
                }
                if (name_part == cover || name_part == tread)
                {
                    rubber.Add(wheel_mesh);
                }
            }
            // Raised lettering and molded ribs must deform with the casing.
            Node3D stamp = part_from(details, "CasingStamp", axle, true);
            stamp.Scale = tire_scale;
            rubber.Add(stamp);
            casings.Add(rubber);
            if (m.quad)
            {
                Node3D spring = part_from(kit, "Coil", frame);
                pistons.Add(spring);
                var target19644 = part_from(details, "Damper", spring);
                target19644.Rotation = target19644.Rotation with { Y = (float)(w.anchor.X > 0.0 ? Math.PI : 0.0) };
                part_from(details, "VentedRotor", axle).Scale = tire_scale;
                Node3D saddle = part_from(details, "BrakeSaddle", mount);
                saddle.Scale = tire_scale;
                calipers.Add(saddle);
                // Triangulated wishbones, upper link and steering or drive shaft.
                GArray arms = new GArray();
                for (int k = 0; k < 3; k++)
                {
                    arms.Add(part_from(kit, "Link", frame));
                }
                arms.Add(part_from(details, "HalfShaft", frame));
                arms.Add(part_from(kit, "Upright", frame));
                links.Add(arms);
            }
            else
            {
                if (w.front)
                {
                    Node3D travel_link = new Node3D();
                    mount.AddChild(travel_link);
                    pistons.Add(travel_link);
                }
                else
                {
                    pistons.Add(part_from(mx, "Arm", mount));
                }
            }
        }
        if (!m.quad)
        {
            GDict drive = catalog(DRIVE);
            for (int i = 0; i < 2; i++)
            {
                string rotor = i == 0 ? "FrontRotor" : "RearRotor";
                Node3D axle = tires[i].AsGodotArray()[0].As<Node3D>();
                part_from(drive, rotor, axle);
                calipers.Add(part_from(drive, rotor + "Caliper", axle.GetParentNode3D()));
                Node3D span = new Node3D();
                frame.AddChild(span);
                chain.Add(span);
                part_from(drive, "RollerChain", span);
            }
            part_from(drive, "RearSprocket", tires[1].AsGodotArray()[0].As<Node3D>());
            chain_wrap = part_from(drive, "ChainWrap", frame);
            part_from(drive, "Countershaft", frame);
        }
        gear.Bind(frame, bar, handle_rest.Basis, forks, needles, tires.Count);
        for (int i = 0; i < tires.Count; i++)
        {
            gear.BindWheel(i, tires[i].AsGodotArray()[0].As<Node3D>(), tires[i].AsGodotArray()[1].AsBasis(), pistons[i].As<Node3D>(), calipers[i].As<Node3D>(), casings[i].AsGodotArray(), m.quad ? links[i].AsGodotArray() : new GArray());
        }
        if (!m.quad)
        {
            gear.BindDrive(clamp_tubes, slider_tubes, monoshock, chain_wrap, chain, handle_rest);
        }
        _make_projectors();
        sync();
        Seat();
    }

    // Mud, dust and water follow heights and distances on the whole machine.
    // Give every part its place at rest once, as rows of its transform.
    private void Seat()
    {
        var hubs = new Dictionary<Node, Vector2>();
        var body = frame.GlobalTransform.AffineInverse();
        foreach (Variant tire in tires)
        {
            var axle = tire.AsGodotArray()[0].As<Node3D>();
            var at = body * axle.GlobalPosition;
            hubs[axle] = new Vector2(at.Y, at.Z);
        }
        foreach (MeshInstance3D part in frame.FindChildren("*", "MeshInstance3D", true, false))
        {
            if (part.CastShadow == GeometryInstance3D.ShadowCastingSetting.ShadowsOnly) continue;
            var rest = body * part.GlobalTransform;
            for (int i = 0; i < 3; i++)
                part.SetInstanceShaderParameter(Rest[i], new Vector4(rest.Basis.X[i], rest.Basis.Y[i], rest.Basis.Z[i], rest.Origin[i]));
            // A turning part passes through every height around its hub.
            for (Node mount = part; mount != frame; mount = mount.GetParent())
                if (hubs.TryGetValue(mount, out var hub)) part.SetInstanceShaderParameter(Hub, hub);
        }
    }

    private void Expose(ShaderMaterial surface, double splash)
    {
        Tire front = vehicle.wheels[0].As<Tire>(), rear = vehicle.wheels[vehicle.wheels.Count - 1].As<Tire>();
        surface.SetShaderParameter("mud_map", MUD);
        surface.SetShaderParameter("splash", splash);
        surface.SetShaderParameter("axles", new Vector4(front.anchor.Z, rear.anchor.Z, (float)rear.radius, Math.Abs(rear.anchor.X)));
        _dustSurfaces.Add(surface);
    }

    public void _make_projectors()
    {
        // A warm flood lights the foreground. A cooler pencil beam extends down
        // the course. Both are unshadowed and shared between split viewports.
        foreach (bool near in new bool[] { false, true })
        {
            SpotLight3D light = new SpotLight3D();
            frame.AddChild(light);
            light.Position = PROJECTORS[vehicle.kind].AsVector3();
            light.Basis = Basis.LookingAt(new Vector3(0.0f, (float)(near ? -.26 : -.097), 1.0f));
            light.SpotAngle = (float)(near ? 43.0 : 21.0);
            light.SpotAngleAttenuation = (float)(near ? 4.8 : 4.1);
            light.SpotRange = (float)(near ? 25.0 : 86.0);
            light.SpotAttenuation = (float)(near ? .89 : .47);
            light.LightColor = new Color(near ? "ffe2ae" : "fff4df");
            light.LightEnergy = (float)(near ? 18.0 : 32.0);
            light.LightSpecular = .22f;
            light.Visible = false;
            if (!vehicle.quad)
            {
                light.Reparent(bar, true);
            }
            beams.Add(light);
        }
        tail = new OmniLight3D();
        frame.AddChild(tail);
        double rear = new GArray { 1.05, 1.0, 1.53, .925, 1.64, 2.36 }[vehicle.kind].AsDouble();
        tail.Position = new Vector3(0.0f, .83f, (float)(-rear - .24));
        tail.LightColor = new Color("ff3316");
        tail.OmniRange = 2.08f;
        tail.LightEnergy = .116f;
        tail.LightSpecular = .16f;
        tail.Visible = false;
    }

    public void headlights(bool on)
    {
        if (on == light_state)
        {
            return;
        }
        light_state = on;
        // Keep the stop lens emissive during the day. In direct sunlight
        // the spill from the lamp should barely tint the ground.
        tail.Visible = on || brake_state;
        tail.LightEnergy = (float)(brake_state ? (on ? .108 : .023) : .041);
        foreach (Variant beamValue in beams)
        {
            Light3D beam = beamValue.As<Light3D>();
            beam.Visible = on;
        }
        if (finishes.ContainsKey("led"))
        {
            finishes["led"].As<ShaderMaterial>().SetShaderParameter("lamp", on ? 5.4 : .36);
        }
    }

    /// <summary>The lights and the daylight for where the machine is. A tunnel keeps most of the sky out.</summary>
    internal void Surround(DesertSky desert, double dt)
    {
        headlights(desert.lamps_at(vehicle));
        _skylight += ((vehicle.Roofed ? .3 : 1) - _skylight) * (1 - Math.Exp(-5 * dt));
        // Write the materials only for a step that can show.
        float shade = (float)Math.Round(_skylight * 32) / 32;
        if (shade == _shade) return;
        _shade = shade;
        foreach (var mat in _dustSurfaces) mat.SetShaderParameter(Skylight, shade);
    }

    public void paint(int index)
    {
        Color tint = PAINTS[Math.Clamp(index, 0, PAINTS.Count - 1)].AsColor();
        foreach (Variant matValue in body_finishes.Keys)
        {
            ShaderMaterial mat = matValue.As<ShaderMaterial>();
            mat.SetShaderParameter("finish", tint.A > 0.0 ? tint : body_finishes[mat].AsColor());
        }
        foreach (Variant matValue in skins)
        {
            ShaderMaterial mat = matValue.As<ShaderMaterial>();
            mat.SetShaderParameter("race_colour", tint);
        }
    }

    public void graphics(int style)
    {
        foreach (Variant matValue in new GArray(outfit.Values))
        {
            ShaderMaterial mat = matValue.As<ShaderMaterial>();
            mat.SetShaderParameter("kit_style", style);
        }
        if (finishes.ContainsKey("heavy_print"))
        {
            finishes["heavy_print"].As<ShaderMaterial>().SetShaderParameter("graphics", style);
        }
        foreach (Variant matValue in body_finishes.Keys)
        {
            ShaderMaterial mat = matValue.As<ShaderMaterial>();
            mat.SetShaderParameter("graphics", style);
        }
        foreach (Variant matValue in skins)
        {
            ShaderMaterial mat = matValue.As<ShaderMaterial>();
            mat.SetShaderParameter("graphics", style);
        }
    }

    public void rims(int index)
    {
        Color tint = RIMS[Math.Clamp(index, 0, RIMS.Count - 1)].AsColor();
        foreach (Variant matValue in rim_finishes.Keys)
        {
            ShaderMaterial mat = matValue.As<ShaderMaterial>();
            mat.SetShaderParameter("finish", tint.A > 0.0 ? tint : rim_finishes[mat].AsColor());
        }
    }

    public void dust(double amount)
    {
        int step = (int)Math.Round((double)(Math.Clamp(amount, 0.0, 1.0) * 255.0), MidpointRounding.AwayFromZero);
        if (dirt_step == step)
        {
            return;
        }
        dirt_step = step;
        foreach (var mat in _dustSurfaces) mat.SetShaderParameter(Buildup, step / 255.0);
    }

    /// <summary>Mud, its dampness, the washed share and the height still wet,
    /// then the height of the last waterline.</summary>
    public void soil(Vector4 coat, double tide)
    {
        // Drying is slow. Write the materials only for a step that can show.
        coat = (coat * 200).Round() / 200;
        float line = Mathf.Round((float)tide * 200) / 200;
        if (coat == _coat && line == _tide) return;
        _coat = coat;
        _tide = line;
        foreach (var mat in _dustSurfaces)
        {
            mat.SetShaderParameter(Coat, coat);
            mat.SetShaderParameter(Tide, line);
        }
    }

    public void wear(VehicleDynamics m)
    {
        dust(m.Dust);
        soil(new Vector4((float)m.Mud, (float)m.Damp, (float)m.Rinse, (float)m.Soak), m.Tide);
    }

    internal (int Dust, Vector4 Coat, float Tide) Worn
    {
        get => (dirt_step, _coat, _tide);
        set
        {
            dust(value.Dust / 255.0);
            soil(value.Coat, value.Tide);
        }
    }

    // Share materials within one rider. Separate instances let the two outfits
    // gather spray independently even when both wear the same colors.
    public ShaderMaterial _rider_material(StringName part, StandardMaterial3D source, bool second)
    {
        string tag = source.ResourceName;
        bool trousers = part.ToString().StartsWith("Pants");
        bool cloth = (tag is "team" or "weave" or "milk" or "kit") && !(part.ToString() is "Helmet" or "GripL" or "GripR");
        bool low = part.ToString().StartsWith("Sole") || part.ToString().StartsWith("Boot");
        string zone = trousers ? "pants" : (low ? "feet" : (cloth ? "fabric" : "gear"));
        string key = tag + zone;
        if (outfit.ContainsKey(key))
        {
            return outfit[key].As<ShaderMaterial>();
        }
        ShaderMaterial mat = new ShaderMaterial();
        Color tint = source.AlbedoColor;
        bool printed = tag is "kit" or "decal";
        if (printed || (tag is "team" or "stripe"))
        {
            tint = new Color(second ? "0788bf" : "e6360d");
            if (!cloth)
            {
                tint = new Color(second ? "0ab5ec" : "fa4517");
            }
        }
        if (cloth)
        {
            mat.Shader = GD.Load<Shader>("res://shaders/cloth.gdshader");
            mat.SetShaderParameter("trousers", trousers);
        }
        else
        {
            mat.Shader = GD.Load<Shader>("res://shaders/rider_gear.gdshader");
            mat.SetShaderParameter("rough", source.Roughness);
            mat.SetShaderParameter("metal", source.Metallic);
            mat.SetShaderParameter("lens", tag == "iridium");
            if (tag == "iridium" && DisplayServer.GetName() != "headless")
            {
                mat.SetShaderParameter("vista", GD.Load<Resource>("res://assets/study/afternoon.hdr"));
            }
            if (tag == "leather")
            {
                mat.SetShaderParameter("panel_patch", true);
                mat.SetShaderParameter("patch_mask", GD.Load<Texture2D>("res://assets/rides/mx_print.png"));
            }
            mat.SetShaderParameter("knitted", tag is "webbing" or "knit" or "leather");
            mat.SetShaderParameter("shell", tag is "shell" or "stripe" or "iridium" or "decal");
            mat.SetShaderParameter("fouling", low ? .74 : (trousers ? .405 : .206));
        }
        if (printed)
        {
            mat.SetShaderParameter("printed", true);
            mat.SetShaderParameter("ink_map", GD.Load<Texture2D>("res://assets/rides/racing_kit.png"));
        }
        mat.SetShaderParameter("tint", tint);
        mat.SetShaderParameter("wear", SAND);
        outfit[key] = mat;
        // A cab keeps most of the spray off its driver.
        Expose(mat, vehicle.caged() ? .3 : 1);
        return mat;
    }

    public void sync() => sync(0.0);
    public void sync(double dt)
    {
        Machine m = vehicle;
        gear.Sync(this, m.physics, m.sand.soil, stance, m.pressure, dt, showroom, test_travel);
        bool braking = m.brake > .11;
        if (brake_state != braking && finishes.ContainsKey("stop"))
        {
            brake_state = braking;
            tail.Visible = light_state || braking;
            tail.LightEnergy = (float)(braking ? (light_state ? .108 : .023) : .041);
            finishes["stop"].As<ShaderMaterial>().SetShaderParameter("lamp", braking ? 4.2 : 1.3);
        }
    }
}
