using Godot;
using System.Reflection;
using Slipcrest.Simulation.Multiplayer;
using Slipcrest.Simulation.Vehicles;

namespace Slipcrest.Runtime;

/// <summary>Whether a pose tells all that one tick of a machine leaves to the next. A copy rides on from
/// the packet beside the machine itself, on ground neither of them may change, as a guest does after every
/// correction. A number that nobody sends shows up here by its own name.</summary>
public partial class PoseFixture : RefCounted
{
    private static readonly FieldInfo[] Body = Fields(typeof(VehicleDynamics)), Wheel = Fields(typeof(Tire));
    /// <summary>How far the last copy came off the line, in metres.</summary>
    public double Last { get; private set; }
    /// <summary>A number to take out of the packet, to see whether it is missed.</summary>
    public string Without { get; set; } = "";
    public string[] Names => [.. Body.Concat(Wheel).Select(Name).Distinct()];

    // Arrays hold what the machine is built of.
    private static FieldInfo[] Fields(Type type) =>
        [.. type.GetFields(BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.DeclaredOnly)
            .Where(field => !field.FieldType.IsArray)];

    private static string Name(FieldInfo number) => number.Name.TrimStart('<', '_').Replace(">k__BackingField", "");

    private static void Copy(VehicleDynamics from, VehicleDynamics to, Predicate<FieldInfo> some)
    {
        foreach (var field in Body)
            if (some(field)) field.SetValue(to, field.GetValue(from));
        for (int i = 0; i < to.Wheels.Length; i++)
            foreach (var field in Wheel)
                if (some(field)) field.SetValue(to.Wheels[i], field.GetValue(from.Wheels[i]));
    }

    private static Transform3D[] Ride(Machine m, Godot.Collections.Array inputs, int ticks)
    {
        var path = new Transform3D[ticks];
        var body = m.physics;
        body.Predicting = true;
        for (int i = 0; i < ticks; i++)
        {
            body.Tick(m.sand.soil, 1 / 120.0, inputs[0].AsDouble(), inputs[1].AsDouble(), inputs[2].AsDouble(),
                inputs[3].AsDouble(), inputs[4].AsDouble(), inputs[5].AsBool());
            path[i] = new(body.Orientation, body.Position);
        }
        return path;
    }

    // How far the centre is off at the worst moment, and a point a metre ahead of it and one above it.
    private static double Apart(Transform3D[] a, Transform3D[] b) =>
        a.Zip(b, (x, y) => (double)x.Origin.DistanceTo(y.Origin) + x.Basis.Z.DistanceTo(y.Basis.Z) + x.Basis.Y.DistanceTo(y.Basis.Y)).Max();

    /// <summary>Rides on with these controls and names what pulls the copy further off than it may be.</summary>
    public string Lost(Machine m, Godot.Collections.Array inputs, int ticks, double most)
    {
        Machine Another() => new(m.sand, m.kind, [m.tire, m.motor, m.power, m.suspension, m.pressure]) { manual = m.manual };
        using Machine told = Another(), copy = Another(), truth = Another();
        if (!FriendPose.apply(told, FriendPose.encode(m), 1)) return "the packet itself is refused";
        Copy(copy.physics, told.physics, field => Name(field) == Without);
        var stream = m.sand.soil.Stream;
        m.sand.soil.Stream = new();
        Copy(m.physics, truth.physics, _ => true);
        Copy(told.physics, copy.physics, _ => true);
        var path = Ride(truth, inputs, ticks);
        double apart = Last = Apart(path, Ride(copy, inputs, ticks));
        var names = new List<string>();
        if (!(apart <= most))
        {
            foreach (string name in Names)
            {
                Copy(m.physics, copy.physics, _ => true);
                Copy(told.physics, copy.physics, field => Name(field) == name);
                if (!(Apart(path, Ride(copy, inputs, ticks)) <= most * .5)) names.Add(name);
            }
            names.Insert(0, $"{apart:F5} m off:");
        }
        m.sand.soil.Stream = stream;
        return string.Join(" ", names);
    }
}
