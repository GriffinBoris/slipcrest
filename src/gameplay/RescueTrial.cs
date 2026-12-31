using Godot;
using Slipcrest.Runtime;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Math;

namespace Slipcrest.Gameplay;

/// <summary>A loaded tow through the marked gate. Recovering or bypassing it invalidates the attempt.</summary>
public partial class RescueTrial : Node3D
{
    private const float HalfWidth = 4.25f;
    private readonly List<Node3D> _flags = new(2);
    private bool _pulled;

    public int driver { get; private set; }
    public double elapsed { get; private set; }
    public bool started { get; private set; }
    public bool finished { get; private set; }
    public bool invalid { get; private set; }
    public double time_left { get; private set; }
    public double progress { get; private set; }
    public double distance { get; private set; }
    public Vector2 origin { get; private set; }

    // Each pull starts beside its place, where nothing solid stands in the way.
    private static readonly (int Place, Vector2 Aside, int Feet)[] Pulls =
        [(Places.Field, new(0, 26), 30), (Places.Flats, new(-4, -16), 90), (Places.Slots, new(0, 0), 180)];

    internal static string Label(int length) => $"{Places.Get(Pulls[length].Place).Name} • {Pulls[length].Feet} ft";
    internal static Vector2 Start(int length) => Places.Get(Pulls[length].Place).At + Pulls[length].Aside;
    internal static double Goal(int length) => .3048 * Pulls[length].Feet;

    public void Reset(int pilot, SandSimulation world, int length)
    {
        double goal = Goal(length);
        var start = Start(length);
        if (distance != goal || origin != start)
        {
            distance = goal;
            origin = start;
            foreach (Node child in GetChildren()) child.Free();
            _flags.Clear();
        }
        driver = pilot;
        elapsed = time_left = progress = 0;
        started = finished = invalid = _pulled = false;
        if (DisplayServer.GetName() == "headless") return;
        if (_flags.Count == 0) MakeGate(world);
        Visible = true;
        Sync(world.Clock);
    }

    public Vector2 Spawn(int index) => origin + new Vector2(0, index == driver ? 6.5f : 0);

    public bool Tick(double dt, VehicleDynamics a, VehicleDynamics b, bool attached, double tension)
    {
        time_left = Max(0, time_left - dt);
        if (finished || invalid) return false;
        if (a.Disabled > 0 || b.Disabled > 0)
        {
            invalid = true;
            return false;
        }
        var back = driver == 0 ? b : a;
        var at = new Vector2(back.Position.X, back.Position.Z) - origin;
        progress = Clamp(at.Y / distance, 0, 1);
        if (!started && !attached) return false;
        started = true;
        elapsed += dt;
        if (attached && tension > .025 && at.Y < 2) _pulled = true;
        if (at.Y < distance) return false;
        if (!_pulled || !attached || Abs(at.X) > HalfWidth || back.Bogged)
        {
            invalid = true;
            return false;
        }
        finished = true;
        time_left = 5;
        return true;
    }

    // A distance dither fades the gate independently for each chase camera.
    private static StandardMaterial3D Material(string tint) => new()
    {
        AlbedoColor = new Color(tint), Roughness = .61f,
        DistanceFadeMode = BaseMaterial3D.DistanceFadeModeEnum.ObjectDither,
        DistanceFadeMinDistance = 4, DistanceFadeMaxDistance = 6
    };

    private static void Part(Node3D parent, Mesh mesh, Vector3 at, Material finish) =>
        parent.AddChild(new MeshInstance3D { Mesh = mesh, Position = at, MaterialOverride = finish });

    private void MakeGate(SandSimulation world)
    {
        var dark = Material("232732");
        var orange = Material("ff6017");
        var fabric = Material("ff521b");
        var black = Material("141a24");
        var shaft = new CylinderMesh { TopRadius = .024f, BottomRadius = .039f, Height = 3.55f };
        var stripe = new CylinderMesh { TopRadius = .042f, BottomRadius = .042f, Height = .22f };
        var cloth = new BoxMesh { Size = new(1.06f, .63f, .013f) };
        var check = new BoxMesh { Size = new(.148f, .148f, .016f) };
        for (int side = -1; side <= 1; side += 2)
        {
            float x = origin.X + side * HalfWidth;
            double z = origin.Y + distance;
            var pole = new Node3D { Position = new(x, (float)world.Height(x, z), (float)z) };
            AddChild(pole);
            Part(pole, shaft, Vector3.Up * 1.5f, dark);
            for (int i = 0; i < 3; i++) Part(pole, stripe, Vector3.Up * (.26f + .52f * i), orange);
            var pivot = new Node3D { Position = Vector3.Up * 3.21f };
            pole.AddChild(pivot);
            _flags.Add(pivot);
            Part(pivot, cloth, new(side * .53f, -.315f, 0), fabric);
            for (int i = 0; i < 6; i++)
            for (int j = i % 2; j < 3; j += 2)
                Part(pivot, check, new(side * (.152f + .148f * i), -.166f - j * .148f, 0), black);
        }
    }

    public void Sync(double t)
    {
        for (int i = 0; i < _flags.Count; i++)
        {
            float angle = (float)(.45 + .14 * Sin(t * 4.3 + i) + .07 * Sin(t * 11));
            _flags[i].Rotation = new(0, i == 0 ? angle : -angle, 0);
        }
    }
}
