using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    // Heights of the skid plate and of the highest point above level ground.
    private static readonly double[] Belly = [.33, .25, .29, .22, .33, .44];
    private static readonly double[] Roof = [1.18, 1.10, 1.51, 1.02, 1.835, 2.01];
    // The corners of the body, the four of the skid plate first. Above it come
    // the flanks and the roof, or the bars and seat of a machine without one.
    private const int Plate = 4;
    private readonly Vector3[] _shell = new Vector3[12];
    private Vector3 _push, _twist;
    // Where the body scrapes hardest and how fast it moves there.
    public Vector3 BodyContact { get; set; }
    public Vector3 Scrub { get; set; }
    // The body lies on the ground, whatever the wheels do.
    public bool Scraping { get; private set; }

    public void Cage(double radius, double reach, double com)
    {
        int n = 0;
        void Ring(double wide, double height, double length)
        {
            for (int side = -1; side <= 1; side += 2)
                for (int end = -1; end <= 1; end += 2)
                    _shell[n++] = new((float)(side * radius * wide), (float)(height - com), (float)(end * reach * length));
        }
        Ring(.58, Belly[_kind], .74);
        Ring(.98, Mix(Belly[_kind], Roof[_kind], .45), .74);
        Ring(.69, Roof[_kind], .5);
    }

    // Everything but the treads touches the ground here, on its wheels or on
    // its roof. The same forces hold up a skid plate and roll a machine over.
    // Returns the hardest blow to anything but the plate as a closing speed.
    private double Ground(SandSimulation sand)
    {
        Scrub = _push = _twist = default;
        Scraping = false;
        // No wheel at a corner reaches down further than this.
        if (Position.Y - sand.Height(Position.X, Position.Z, Position.Y) > Com + Wheelbase) return 0;
        double hardest = 0, blow = 0;
        var dent = Vector3.Up;
        for (int i = 0; i < _shell.Length; i++)
            blow = Max(blow, Press(sand, Orientation * _shell[i], i < Plate, ref hardest, ref dent));
        foreach (var w in _wheels)
        {
            var center = Orientation * (w.anchor + Vector3.Up * (float)w.compression);
            var n = sand.Support((double)Position.X + center.X, (double)Position.Z + center.Z, Position.Y);
            // A wheel laid over past its tread rests on the edge of its outer face.
            if (w.contact || n.Dot(Orientation.Y) > .35) continue;
            var down = -n.Slide(Orientation.X).Normalized();
            blow = Max(blow, Press(sand, center + down * (float)w.radius
                - Orientation.X * Sign(n.Dot(Orientation.X)) * (float)w.width * .5f, false, ref hardest, ref dent));
        }
        // A tick carries four marks at most, and the wheels come first.
        double speed = Scrub.Length();
        if (hardest <= 0 || Contacts >= 4 || speed < 1.5) return blow;
        sand.Imprint(BodyContact, BodyContact - Scrub.Slide(dent) * (float)_dt, .2, .65 * Min(1.5, hardest / Gravity),
            Min(5, speed * .5), _dt, 0, .34, 0, Vector2.Up, 0, 0, .5, 0, 0, 0, 0, 0);
        return blow;
    }

    // A corner presses a trench instead of stopping dead. More of it bears as it
    // sinks, and sand shoved aside does not push back, so little of the blow returns.
    private double Press(SandSimulation sand, Vector3 arm, bool plate, ref double hardest, ref Vector3 dent)
    {
        var p = Position + arm;
        // The planks of a deck are thin. What hangs further below their top than this is under
        // them, and meets the ground there.
        double y = Min(Position.Y, p.Y + .4), depth = sand.Height(p.X, p.Z, y) - p.Y;
        if (depth <= 0) return 0;
        Scraping = true;
        // A stiff frame bridges the ridges between the tracks.
        var n = sand.Support(p.X, p.Z, y);
        depth *= n.Y;
        var motion = Velocity + Spin.Cross(arm);
        double closing = -motion.Dot(n);
        double loose = plate || sand.Under(p.X, p.Z, y) ? 0 : sand.Layers(p.X, p.Z, sand.Offset(p.X, p.Z)).X;
        double back = plate ? .35 : Mix(.3, 0, loose);
        double push = Max(0, 150 * depth * (1 + 8 * depth) * (closing > 0 ? 1 : back) + 6 * Min(1, 25 * depth) * closing);
        var slide = motion.Slide(n);
        double speed = slide.Length();
        // A smooth plate skates. Tubes, bars and rims plow. At speed each one
        // drives a heap of loose sand along, which grows no heavier than this.
        // It slows a long slide down a dune and matters little in a hard blow.
        double heap = loose * Min(1, 1600 * .3 * depth * speed * speed / Mass);
        double drag = Min((plate ? .2 : .4) * push + heap, speed / (8 * _dt));
        var force = (n * (float)push - (speed > .01 ? slide / (float)speed * (float)drag : default)) * (float)Mass;
        _push += force;
        _twist += arm.Cross(force);
        if (closing > 2) Impact = Max(Impact, Min(1, closing * .085));
        if (push > hardest)
        {
            hardest = push;
            dent = n;
            BodyContact = p;
            Scrub = motion;
        }
        return plate ? 0 : closing;
    }
}
