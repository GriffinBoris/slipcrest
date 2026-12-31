using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;
using static System.Math;

namespace Slipcrest.Camera;

/// <summary>The arm that holds a camera behind what it looks at. Tunnels, walls and
/// boulders shorten it, ground and water lift its far end.</summary>
internal struct Boom
{
    // How close a wall may come, and the shortest arm. A shorter one would have no direction.
    private const float Room = .3f, Least = .6f;
    // Shares of the arm in a second. A wall that comes between draws the camera in within
    // a moment, but faster than anything rides toward one.
    private const double In = 6, Out = 1.2;
    private double _share;

    /// <summary>A point ahead of the machine, pulled back out of any wall.</summary>
    internal static Vector3 Aim(SandSimulation sand, Vector3 body, Vector3 ahead) =>
        body.Lerp(ahead, (float)(Bore(sand, body, ahead) * Solid(sand, body, ahead)));

    /// <summary>Where the camera can stand. It keeps so many metres above the ground.
    /// Without a last place to come from it is there at once.</summary>
    internal Vector3 Stand(SandSimulation sand, Vector3 target, Vector3 pos, double above, double clock, double dt, bool placed)
    {
        double least = Min(1, Least / Max(Least, target.DistanceTo(pos))), bore = Max(least, Bore(sand, target, pos));
        pos = Lifted(sand, target, target.Lerp(pos, (float)bore), above);
        // A wave lifts it as it passes, or it would look out from inside the water.
        if (!sand.Under(pos.X, pos.Z, pos.Y)) pos.Y = (float)Max(pos.Y, sand.WaterLevel(pos.X, pos.Z, clock) + .45);
        double free = Max(least, bore * Solid(sand, target, pos));
        _share = placed ? Clamp(free, _share - dt * In, _share + dt * Out) : free;
        return target.Lerp(pos, (float)Min(1, _share / bore));
    }

    // The whole arm clears the ground as it really lies, not only its end.
    private static Vector3 Lifted(SandSimulation sand, Vector3 target, Vector3 pos, double above)
    {
        for (int i = 1; i <= 9; ++i)
        {
            double t = i / 9.0;
            var probe = target.Lerp(pos, (float)t);
            pos.Y = (float)(pos.Y + Max(0, (sand.Height(probe.X, probe.Z, target.Y) + above - probe.Y) / t));
        }
        return pos;
    }

    private static double Bore(SandSimulation sand, Vector3 from, Vector3 to) =>
        sand.Field is { } field && Groundwork.Passage(from.X, from.Z) is { } passage ? passage.Sight(from, to, Room, field.Base(from.X, from.Z)) : 1;

    private static double Solid(SandSimulation sand, Vector3 from, Vector3 to) =>
        sand.Field == null ? 1 : Groundwork.Solids.Sight(from, to, Room);
}
