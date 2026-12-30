using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;
using static System.Math;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

// Rides through the places that have their own fine ground, with the same
// contacts and solver as the game.
public partial class PlacesFixture : RefCounted
{
    public double Rock(double x, double z) => TerrainField.Sundial(x, z).X;
    public int Boulders => World.Boulders.All.Length;

    /// <summary>The largest gap in metres between the drawn top of a boulder and
    /// the stone a wheel meets, over its middle.</summary>
    public double BoulderGap(int id)
    {
        using var sand = new Sand();
        var pose = World.Boulders.All[id];
        // Stones lean on each other, so compare with the whole pile.
        var pile = World.Boulders.All.Where(other => new Vector2(other.X - pose.X, other.Z - pose.Z).Length() < 1.4f * (other.Size + pose.Size))
            .Select(other => (Frame: World.Boulders.Frame(other), Faces: World.Boulders.Shape(other).GetFaces())).ToArray();
        double worst = 0;
        for (int k = 0; k < 5; k++)
        {
            var at = new Vector2(pose.X, pose.Z) + (k == 0 ? Vector2.Zero : Vector2.FromAngle(k * Mathf.Pi / 2) * .3f * pose.Size);
            // The survey holds a sample every quarter of a metre.
            at = (at * 4).Round() / 4;
            float top = float.NegativeInfinity;
            foreach (var (frame, faces) in pile)
                for (int i = 0; i < faces.Length; i += 3)
                {
                    var hit = Geometry3D.RayIntersectsTriangle(new(at.X, 400, at.Y), Vector3.Down, frame * faces[i], frame * faces[i + 1], frame * faces[i + 2]);
                    if (hit.VariantType != Variant.Type.Nil) top = Max(top, hit.AsVector3().Y);
                }
            double ground = sand.@base(at.X, at.Y);
            if (top > sand.field.Drawn(at.X, at.Y) + .1) worst = Max(worst, Abs(top - ground));
        }
        return worst;
    }

    /// <summary>Follow a line and report how it went.</summary>
    public Godot.Collections.Dictionary Ride(Vector2[] line, int model, double pace, double limit = 60)
    {
        using var sand = new Sand();
        using var scenery = new DesertMap();
        using var rider = Machine.Create(sand, model);
        using var riders = new GArray { rider };
        var nose = line[1] - line[0];
        rider.spawn(line[0], Atan2(nose.X, nose.Y));
        const double dt = 1.0 / 120;
        int goal = 1, tick = 0;
        double air = 0, sunk = 0, jolt = 0, reverse = 0, last = 0;
        float high = rider.p.Y;
        for (; tick < limit * 120 && goal < line.Length && rider.crash_count == 0; tick++)
        {
            var p = new Vector2(rider.p.X, rider.p.Z);
            var ahead = line[goal] - p;
            if (ahead.Length() < 2.2f || (line[goal] - line[goal - 1]).Dot(ahead) < 0)
            {
                goal++;
                last = tick;
                continue;
            }
            nose = new Vector2(rider.basis.Z.X, rider.basis.Z.Z).Normalized();
            double speed = rider.v.Dot(rider.basis.Z), turn = Clamp(1.9 * nose.AngleTo(ahead), -1, 1);
            double target = Min(pace, 2.5 + ahead.Length() * .8 + 2);
            // Rock back once when a ledge holds the machine, as a rider would.
            if (Abs(speed) < .25 && tick - last > 240 && reverse <= 0) (reverse, last) = (90, tick);
            reverse--;
            double gas = reverse > 0 ? 0 : Clamp((target - speed) * .30 + .22, 0, 1), stop = reverse > 0 ? .7 : Clamp((speed - target) * .2, 0, .8);
            scenery.follow(sand, riders);
            var before = rider.v;
            rider.step(dt, gas, stop, turn, 0, 0, false);
            scenery.contact(rider);
            sand.settle(dt);
            if (!rider.p.IsFinite()) break;
            jolt = Max(jolt, (rider.v - before).Length());
            air = Max(air, rider.air);
            high = Max(high, rider.p.Y);
            sunk = Max(sunk, sand.@base(rider.p.X, rider.p.Z) - rider.p.Y);
        }
        return new()
        {
            ["done"] = goal >= line.Length, ["goal"] = goal, ["seconds"] = tick * dt, ["crashes"] = rider.crash_count, ["air"] = air,
            ["sunk"] = sunk, ["jolt"] = jolt, ["high"] = high, ["at"] = rider.p, ["finite"] = rider.p.IsFinite()
        };
    }
}
