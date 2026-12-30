#nullable disable
using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

/// <summary>Copper Wells, the ore yard and the roadside stops. Every building
/// is a model from tools/town.py.</summary>
public partial class Outposts : DesertCamp
{
    private const float Reach = 580;
    // Models that stand on the ground, and the stops that lean with it.
    private readonly List<Node3D> _yards = [], _stops = [];
    private readonly List<Node3D> crates = [];
    internal readonly List<Node3D> rotors = [];
    private bool seated;

    internal enum Kind { Mill, Tower, Rail, Wreck }
    internal readonly record struct Fixture(Kind Kind, Vector2 At, float Yaw, string Sign = null)
    {
        internal Transform3D Pose(Sand sand)
        {
            float y = (float)sand.@base(At.X, At.Y);
            var turn = new Basis(Vector3.Up, Yaw);
            if (Kind is Kind.Wreck or Kind.Rail)
            {
                var up = new Vector3((float)(sand.@base(At.X - 2, At.Y) - sand.@base(At.X + 2, At.Y)),
                    4, (float)(sand.@base(At.X, At.Y - 2) - sand.@base(At.X, At.Y + 2)));
                turn = new Basis(new Quaternion(Vector3.Up, up.Normalized())) * turn;
            }
            if (Kind == Kind.Wreck)
            {
                y -= .57f;
                turn *= new Basis(Vector3.Back, .21f);
            }
            return new(turn, new(At.X, y, At.Y));
        }

        internal Vector4[] Contacts(Sand sand)
        {
            var pose = Pose(sand);
            Vector4 Ball(float x, float y, float z, float r)
            {
                var p = pose * new Vector3(x, y, z);
                return new(p.X, p.Y, p.Z, r);
            }
            if (Kind == Kind.Wreck)
                return [Ball(0, 1, -1.4f, 1), Ball(0, 1.2f, 0, 1.17f), Ball(0, 1, 1.4f, 1)];
            if (Kind == Kind.Rail)
            {
                var rail = new Vector4[13];
                for (int i = 0; i < rail.Length; i++) rail[i] = Ball(-3 + .5f * i, .79f, 0, .43f);
                return rail;
            }
            bool pump = Kind == Kind.Mill;
            var shaft = new Vector4[pump ? 11 : 14];
            for (int i = 0; i < shaft.Length; i++)
                shaft[i] = Ball(0, i + .5f, 0, pump ? 2 - .13f * i : 1.2f - .052f * i);
            return shaft;
        }
    }

    // Pumps stand near water. Pairs of rails and radio towers mark road
    // junctions, river crossings and the salt run.
    internal static readonly Fixture[] Stops =
    [
        new(Kind.Mill, new(23, 47), -.44f),
        new(Kind.Rail, new(-248, -244), Mathf.Pi / 2, "COPPER WELLS"),
        new(Kind.Mill, new(-264, -218), -.53f),
        new(Kind.Wreck, new(380, 402), .6f),
        new(Kind.Rail, new(-495, 406), Mathf.Pi / 2, "SIX PACK"),
        new(Kind.Tower, new(-988, 1002), -.4f),
        new(Kind.Rail, new(-977, 1003), 0, "HIGH DIVIDE"),
        new(Kind.Rail, new(70, 1170), Mathf.Pi, "STAR PASS"),
        new(Kind.Mill, new(90, 1184), -.4f),
        new(Kind.Tower, new(1118, 905), -.3f),
        new(Kind.Mill, new(592, 185), -.37f),
        new(Kind.Mill, new(461, -446), -.5f),
        new(Kind.Wreck, new(452, -868), -.45f),
        new(Kind.Rail, new(Wash.X + 81, Wash.Z - 88), Mathf.Pi, "HERON WASH"),
        new(Kind.Mill, new(Wash.X + 91, Wash.Z - 81), -.48f),
        new(Kind.Tower, new(1281, -1181), .7f),
        new(Kind.Rail, new(1295, -1161), Mathf.Pi, "MIRAGE FLATS"),
        new(Kind.Rail, new(1293, -376), Mathf.Pi, "1/2 MI"),
        new(Kind.Wreck, new(1513, -1073), -.52f),
        new(Kind.Mill, new(326, -1609), -.4f),
        new(Kind.Tower, new(240, -2299), .8f),
        new(Kind.Rail, new(227, -2296), Mathf.Pi, "ALDER FLATS"),
        new(Kind.Tower, new(-118, -2495), -.55f)
    ];

    // In the order tools/town_layout.py paints them.
    private static readonly string[] Boards =
        ["COPPER WELLS", "SIX PACK", "HIGH DIVIDE", "STAR PASS", "HERON WASH", "MIRAGE FLATS", "1/2 MI", "ALDER FLATS"];

    public override void _Ready()
    {
        Town();
        OreYard();
        SixPack();
        foreach (var stop in Stops)
        {
            _stops.Add(stop.Kind switch
            {
                Kind.Mill => Pump(rotors.Count * .79f),
                Kind.Rail => Raise("board" + Array.IndexOf(Boards, stop.Sign), 45),
                Kind.Tower => Prop(CampModels.Get("tall_mast", FLAME), Reach),
                _ => Prop(VehicleRig.catalog(VehicleRig.HEAVY)["Truck"].AsGodotArray()[0].As<Mesh>(), 155)
            });
            if (stop.Kind == Kind.Wreck)
                ((MeshInstance3D)_stops[^1]).MaterialOverride = new StandardMaterial3D { AlbedoColor = new Color("73381f"), Roughness = .98f };
        }
    }

    private MeshInstance3D Prop(Mesh mesh, float end)
    {
        var item = new MeshInstance3D { Mesh = mesh, VisibilityRangeEnd = end };
        AddChild(item);
        return item;
    }

    /// <summary>A building near the camera and its plain form beyond.</summary>
    private MeshInstance3D Raise(string name, float near)
    {
        var item = Prop(CampModels.Building(name), near);
        item.AddChild(new MeshInstance3D
        {
            Mesh = CampModels.Building(name + "_far"), VisibilityRangeBegin = near, VisibilityRangeEnd = Reach
        });
        return item;
    }

    private MeshInstance3D Raise(string name, float near, Vector2 at, float yaw = 0)
    {
        var item = Raise(name, near);
        item.Position = new(at.X, 0, at.Y);
        item.Rotation = new(0, yaw, 0);
        _yards.Add(item);
        return item;
    }

    private void Lamp(Node3D parent, Vector3 at, float range)
    {
        var lamp = new OmniLight3D
        {
            Position = at, OmniRange = range, LightColor = new Color("ffd3a0"),
            DistanceFadeEnabled = true, DistanceFadeBegin = 75
        };
        poles.Add(lamp);
        parent.AddChild(lamp);
    }

    private MeshInstance3D Pump(float phase)
    {
        var tower = Prop(CampModels.Get("mill", FLAME), Reach);
        var wheel = new MeshInstance3D
        {
            Mesh = CampModels.Get("mill_rotor", FLAME), Position = new(0, 11.15f, -1),
            Rotation = new(0, 0, phase), VisibilityRangeEnd = Reach
        };
        tower.AddChild(wheel);
        rotors.Add(wheel);
        return tower;
    }

    private void Town()
    {
        var canopy = Raise("canopy", 75, District.GARAGE);
        Lamp(canopy, new(0, 4.82f, -3.1f), 10);
        Lamp(canopy, new(0, 4.82f, 3.1f), 10);
        for (int i = 0; i < District.SHOPS.Length; i++)
        {
            var lot = District.SHOPS[i];
            var shop = Raise("shop" + i, 70, District.GARAGE + lot, lot.X > 0 ? Mathf.Pi : 0);
            Lamp(shop, new(7.1f, 3.3f, 0), 7.5f);
        }
        Raise("totem", 75, District.GARAGE + District.PRICES, Mathf.Pi / 2);
        Raise("line", 80, District.GARAGE + new Vector2(District.Wires, 0));
    }

    private void OreYard()
    {
        for (int i = 0; i < District.CRUSHERS.Length; i++)
            Raise(i == 0 ? "crusher21" : "crusher13", 75, District.MINE + District.CRUSHERS[i]);
        Raise("conveyor", 85, District.MINE);
    }

    private void SixPack()
    {
        for (int i = 0; i < 6; i++)
        {
            for (int side = 0; side < 2; side++)
                Raise($"beacon{i}{side}", 55, District.PARK + new Vector2(side == 0 ? 8 : -8, 34 + 57 * i));
            crates.Add(Prop(CampModels.Building("cache"), Reach));
        }
    }

    public void sync(Sand world)
    {
        if (seated) return;
        seated = true;
        foreach (var item in _yards)
            item.Position = item.Position with { Y = (float)world.@base(item.Position.X, item.Position.Z) };
        for (int i = 0; i < Stops.Length; i++) _stops[i].Transform = Stops[i].Pose(world);
    }

    public override void _Process(double dt)
    {
        for (int i = 0; i < rotors.Count; i++) rotors[i].RotateZ((float)(dt * (.62 + .065 * i)));
    }

    public void salvage(RideGame g)
    {
        if (g.atlas.caches.Length == 0)
        {
            return;
        }
        for (int i = 0; i < crates.Count; i++)
        {
            Vector2 at = g.atlas.caches[i];
            Node3D item = crates[i];
            item.Visible = g.atlas.local(g) && (g.atlas.parts & (1 << i)) == 0;
            if (item.Visible && (item.Position.X != at.X || item.Position.Z != at.Y))
            {
                item.Position = new Vector3(at.X, (float)g.sand.@base(at.X, at.Y), at.Y);
            }
        }
    }
}
