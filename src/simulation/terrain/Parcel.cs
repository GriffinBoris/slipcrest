using Godot;

namespace Slipcrest.Simulation.Terrain;

// Serializable view of a grain packet. Live launches allocate no Godot objects.
public partial class Parcel : RefCounted
{
    internal Motion Motion;
    internal Load Load = new() { Fineness = -1 };
    public Vector3 pos { get => Motion.Position; set => Motion.Position = value; }
    public Vector3 velocity { get => Motion.Velocity; set => Motion.Velocity = value; }
    public double amount { get => Load.Amount; set => Load.Amount = value; }
    public Vector2 spread { get => Load.Spread; set => Load.Spread = value; }
    public double update { get => Motion.Update; set => Motion.Update = value; }
    public double age { get => Motion.Age; set => Motion.Age = value; }
    public double moisture { get => Load.Moisture; set => Load.Moisture = value; }
    public bool bounced { get => Load.Bounced; set => Load.Bounced = value; }
    public double fineness { get => Load.Fineness; set => Load.Fineness = value; }
    public Vector3 acceleration(Vector3 wind) => Load.Acceleration(velocity, wind);
}

internal struct Motion
{
    internal Vector3 Position, Velocity;
    internal double Update, Age;
}

internal struct Load
{
    internal double Amount, Moisture, Fineness;
    internal Vector2 Spread;
    internal bool Bounced;

    internal readonly Vector3 Acceleration(Vector3 velocity, Vector3 wind)
    {
        double factor = Fineness < 0 ? .13 : .064 + .132 * Fineness;
        double area = Fineness < 0 ? .12 - .049 * Moisture : (.079 + .082 * Fineness) * (1 - .41 * Moisture);
        var relative = velocity - wind * (float)factor;
        return Vector3.Down * 9.81f - relative * (float)(area * relative.Length());
    }
}
