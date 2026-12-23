#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using Slipcrest.Camera;

namespace Slipcrest.Runtime;

public partial class GarageBay : Node3D
{
    public static readonly Color STEEL = new Color("47515b");
    public static readonly Color DARK = new Color("1e2831");
    public static readonly Color ORANGE = new Color("ff4f14");
    public static readonly Color WHITE = new Color("f4edde");
    public GArray medals = new GArray();
    public GDict mats = new GDict();
    public Vector3 eye = Vector3.Zero;
    public double turn = 0.0;
    public double tilt = 0.0;
    public bool ready_bay = false;

    public MeshInstance3D block(Vector3 p, Vector3 s, Color c) => block(p, s, c, false);
    public MeshInstance3D block(Vector3 p, Vector3 s, Color c, bool hot)
    {
        MeshInstance3D node = new MeshInstance3D();
        BoxMesh mesh = new BoxMesh();
        mesh.Size = s;
        node.Mesh = mesh;
        Vector4 key = new Vector4(c.R, c.G, c.B, (float)(hot ? 1.0 : 0.0));
        if (!mats.ContainsKey(key))
        {
            StandardMaterial3D mat = new StandardMaterial3D();
            mat.AlbedoColor = c;
            mat.Metallic = (float)(c == STEEL ? .33 : .09);
            mat.Roughness = .52f;
            mat.EmissionEnabled = hot;
            mat.Emission = c;
            mat.EmissionEnergyMultiplier = 4.0f;
            mats[key] = mat;
        }
        mesh.Material = mats[key].As<Material>();
        node.Position = p;
        AddChild(node);
        return node;
    }

    public void show_vehicle(Sand sand, Vector2 at)
    {
        Visible = true;
        Position = new Vector3(at.X, (float)(sand.@base(at.X, at.Y) + 4.0), at.Y);
        if (ready_bay || DisplayServer.GetName() == "headless")
        {
            return;
        }
        ready_bay = true;
        block(new Vector3(0, -.304f, 0), new Vector3(21, .59f, 19), DARK);
        for (int x = -5; x < 5; x++)
        {
            for (int z = -4; z < 4; z++)
            {
                block(new Vector3(x * 2 + 1, -.04f, z * 2 + 1), new Vector3(1.992f, .08f, 1.992f), (x + z) % 2 != 0 ? new Color("686b6a") : new Color("656864"));
            }
        }
        foreach (int side in new int[] { -1, 1 })
        {
            block(new Vector3(2 * side, .004f, 0), new Vector3(.086f, .006f, 6.4f), WHITE);
            for (int k = 0; k < 8; k++)
            {
                var target3017 = block(new Vector3((float)(2.18 * side), .004f, (float)(-3.0 + k * .23)), new Vector3(.22f, .005f, .103f), ORANGE);
                target3017.Rotation = target3017.Rotation with { Y = .49f };
            }
            block(new Vector3(0, .004f, (float)(3.2 * side)), new Vector3(4.1f, .006f, .089f), ORANGE);
            foreach (double x in new double[] { -6.0, 6.0 })
            {
                block(new Vector3((float)x, 2.61f, (float)(side * 6.6)), new Vector3(.18f, 5.22f, .22f), STEEL);
                block(new Vector3((float)x, .57f, (float)(side * 6.6)), new Vector3(.24f, 1.14f, .28f), ORANGE);
            }
        }
        // Slatted rear wall, service shelves and LED panels.
        for (int k = 0; k < 70; k++)
        {
            block(new Vector3(-6.0f, 2.5f, (float)(k * .19 - 6.55)), new Vector3(.09f, 5, .186f), k % 2 != 0 ? DARK : STEEL);
        }
        foreach (double x in new double[] { -5.0, -2.0, 1.0, 4.0 })
        {
            block(new Vector3((float)x, 5.25f, 0), new Vector3(.15f, .22f, 14.0f), STEEL);
            block(new Vector3((float)x, 5.11f, 0), new Vector3(.095f, .045f, 8.0f), WHITE, true);
        }
        block(new Vector3(0, 5.46f, 0), new Vector3(12.4f, .12f, 13.62f), STEEL);
        block(new Vector3(-5.91f, 2.0f, 0), new Vector3(.088f, .15f, 13.2f), ORANGE);
        Label3D logo = new Label3D();
        AddChild(logo);
        logo.Text = "MOTORSPORT";
        logo.Font = GD.Load<FontFile>("res://assets/fonts/BarlowCondensed-BlackItalic.ttf");
        logo.FontSize = 132;
        logo.PixelSize = .004f;
        logo.Position = new Vector3(-5.84f, 2.44f, -1.18f);
        logo.Rotation = logo.Rotation with { Y = (float)(Math.PI * .5) };
        logo.OutlineSize = 0;
        logo.Modulate = WHITE;
        for (int n = -2; n < 3; n++)
        {
            double z = n * 1.85;
            block(new Vector3(-5.36f, .58f, (float)z), new Vector3(.98f, 1.16f, 1.83f), DARK);
            block(new Vector3(-5.36f, 1.17f, (float)z), new Vector3(1.06f, .065f, 1.86f), STEEL);
            for (int j = 0; j < 5; j++)
            {
                block(new Vector3(-4.86f, (float)(.19 + .2 * j), (float)z), new Vector3(.04f, .173f, 1.74f), n % 2 != 0 ? ORANGE : STEEL);
                block(new Vector3(-4.823f, (float)(.25 + .2 * j), (float)z), new Vector3(.041f, .023f, 1.12f), WHITE);
            }
        }
        for (int k = 0; k < 3; k++)
        {
            Vector3 center = new Vector3(-5.22f, 1.23f, (float)(.66 - k * .66));
            medals.Add(new GArray
            {
                block(center, new Vector3(.23f, .092f, .32f), DARK),
                block(center + Vector3.Up * .2f, new Vector3(.06f, .39f, .11f), new Color("eca746")),
                block(center + Vector3.Up * .44f, new Vector3(.11f, .19f, .19f), new Color("ffca57"), true)
            });
            medals[k].AsGodotArray()[2].As<Node3D>().Rotation = medals[k].AsGodotArray()[2].As<Node3D>().Rotation with { X = (float)(Math.PI / 4.0) };
        }
        foreach (double z in new double[] { -3.0, 3.0 })
        {
            OmniLight3D light = new OmniLight3D();
            light.Position = new Vector3(2.0f, 3.87f, (float)z);
            light.LightColor = z < 0.0 ? new Color("ffe8cf") : new Color("deebff");
            light.LightEnergy = 5.6f;
            light.OmniRange = 10.0f;
            light.ShadowEnabled = true;
            AddChild(light);
        }
    }

    public void award(int count)
    {
        for (int k = 0; k < medals.Count; k++)
        {
            foreach (Variant partValue in medals[k].AsGodotArray())
            {
                Node3D part = partValue.As<Node3D>();
                part.Visible = k < count;
            }
        }
    }

    public void orbit(ChaseCamera cam, double t, Machine m) => orbit(cam, t, m, false);
    public void orbit(ChaseCamera cam, double t, Machine m, bool lab)
    {
        if (lab)
        {
            // Leave the entire wheel line above the plot. A stable camera
            // makes the difference between two damper settings readable.
            double distance = m.kind == Machine.TRUCK ? 14.4 : (m.caged() ? 11.2 : 9.7);
            cam.Position = Position + new Vector3((float)(distance * .953), 1.55f, (float)(distance * .303));
            cam.LookAt(Position + Vector3.Up * 1.04f, Vector3.Up);
            cam.RotateY(.211f);
            cam.RotateObjectLocal(Vector3.Right, -.137f);
            cam.Fov = 33.0f;
            cam.Far = 5400.0f;
            return;
        }
        double angle = 1.18 + Math.Sin(t * .34) * .5;
        double d = m.kind == Machine.TRUCK ? 9.3 : (m.caged() ? 7.12 : 5.2);
        cam.Position = Position + new Vector3((float)(d * Math.Sin(angle)), (float)(1.52 + .36 * Math.Sin(t * .31)), (float)(d * Math.Cos(angle)));
        cam.LookAt(Position + Vector3.Up * (float)(m.caged() ? 1.0 : .88), Vector3.Up);
        cam.RotateY(.177f);
        cam.Fov = 33.0f;
        cam.Far = 5400.0f;
    }

    public void walk_start()
    {
        eye = new Vector3(3.48f, 1.5f, 3.94f);
        turn = .724;
        tilt = -.135;
    }

    public void walk(ChaseCamera cam, int id, double dt, Machine m)
    {
        Vector2 motion = Vector2.Zero;
        Vector2 look = Vector2.Zero;
        if (id < 0)
        {
            motion = new Vector2((float)(RideControls.key((int)Key.D) - RideControls.key((int)Key.A)), (float)(RideControls.key((int)Key.S) - RideControls.key((int)Key.W)));
            look = new Vector2((float)(RideControls.key((int)Key.Left) - RideControls.key((int)Key.Right)), (float)(RideControls.key((int)Key.Up) - RideControls.key((int)Key.Down)));
        }
        else
        {
            motion = new Vector2((float)RideControls.axis(Godot.Input.GetJoyAxis(id, JoyAxis.LeftX)), (float)RideControls.axis(Godot.Input.GetJoyAxis(id, JoyAxis.LeftY)));
            look = -new Vector2((float)RideControls.axis(Godot.Input.GetJoyAxis(id, JoyAxis.RightX)), (float)RideControls.axis(Godot.Input.GetJoyAxis(id, JoyAxis.RightY)));
        }
        turn += look.X * dt * 2.15;
        tilt = Math.Clamp(tilt + look.Y * dt * 1.65, -1.27, .76);
        Vector3 next = eye + new Basis(Vector3.Up, (float)turn) * new Vector3(motion.X, 0, motion.Y).LimitLength() * (float)dt * 2.84f;
        next = next.Clamp(new Vector3(-4.47f, 1.5f, -5.96f), new Vector3(5.6f, 1.5f, 5.96f));
        if (Math.Abs(next.X) > m.body_radius + .32 || Math.Abs(next.Z) > m.body_reach + m.body_radius + .51)
        {
            eye = next;
        }
        cam.Position = Position + eye;
        cam.Rotation = new Vector3((float)tilt, (float)turn, 0.0f);
        cam.Fov = 69.0f;
    }
}
