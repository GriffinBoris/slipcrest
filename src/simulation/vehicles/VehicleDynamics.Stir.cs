using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

/// <summary>What one tire, or the nose of the frame, does to the water in
/// newtons, metres and metres a second. At lies on the surface. Heap is the force
/// that pushes water ahead, Aside what it leans on it with, Thrown what the lugs
/// kick back and Slip how much faster than the water they run.</summary>
public readonly record struct Stir(Vector3 At, Vector3 Motion, double Depth, double Draft, double Girth,
    double Heap, double Aside, double Thrown, double Slip)
{
    public double Speed => Sqrt(Motion.X * Motion.X + Motion.Z * Motion.Z);
}

public partial class VehicleDynamics
{
    public const int Stirrers = 5;

    /// <summary>The same forces that carry the machine, worked out from its pose
    /// alone, so a wake looks the same to every rider in a room and in a replay.
    /// One entry per tire and one for the frame. No depth means it is dry.</summary>
    internal void Stirs(SandSimulation sand, Span<Stir> stirs)
    {
        stirs.Clear();
        var basis = Orientation;
        double leftWake = 0, rightWake = 0, fore = double.NegativeInfinity, swell = double.NaN;
        for (int i = 0; i < _wheels.Length; i++)
        {
            var tire = _wheels[i];
            var arm = basis * tire.anchor;
            var hub = arm + basis.Y * (float)tire.compression;
            var at = Position + hub;
            double bed = tire.contact ? tire.hit.Y + tire.sink : sand.Height(at.X, at.Z);
            var wash = sand.Water(at.X, at.Z, bed);
            if (wash.Depth <= 0) continue;
            if (tire.front) fore = Max(fore, wash.Surface);
            var wet = Immersion(tire, wash, at.Y, basis, tire.anchor.X < 0 ? rightWake : leftWake, Velocity, Spin);
            if (wet.Height <= 0) continue;
            if (tire.front && tire.anchor.X < 0) rightWake = wet.Height;
            else if (tire.front) leftWake = wet.Height;
            if (double.IsNaN(swell)) swell = at.Z < Coast.Blend ? Surf.Rise(at.X, at.Z, Velocity.X, Velocity.Z, sand.SeaClock) : 0;
            var motion = Velocity + Spin.Cross(hub + Vector3.Up * (float)wet.Center);
            var left = Sideways(tire, basis);
            var push = Stroke(tire, wet, motion, left, swell - motion.Y);
            stirs[i] = new(new(at.X, (float)wash.Surface, at.Z), motion, wash.Depth, wet.Height, tire.width,
                push.Heap, push.Across, Max(0, push.Load), tire.speed * tire.radius - motion.Dot(left.Cross(Vector3.Up)));
        }
        var foot = Keel(basis, 1);
        double draft = Min(fore - Position.Y - foot.Y, Com);
        if (draft <= 0) return;
        var ahead = Velocity + Spin.Cross(foot);
        double width = Hulls[_kind].Width;
        var nose = Position + foot + basis.Z * (float)(.25 * FrameLength);
        stirs[_wheels.Length] = new(new(nose.X, (float)fore, nose.Z), ahead, 1, draft, width,
            Plough(draft, 1, basis, ahead).Drag * Abs(ahead.Dot(basis.Z)), 0, 0, 0);
    }
}
