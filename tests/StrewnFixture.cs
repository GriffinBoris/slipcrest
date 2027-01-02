using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;
using static System.Math;
using Report = Godot.Collections.Dictionary;

namespace Slipcrest.Runtime;

/// <summary>The rules for loose natural pieces on a made-up coast: a beach, a flow
/// of lava, a canyon in sandstone and a salt flat side by side along X.</summary>
public partial class StrewnFixture : RefCounted
{
    private const double Canyon = 700, Floor = 9;
    private static readonly Rect2 Area = new(-1000, -250, 2400, 500);

    // The land rises from the sea towards +Z. The canyon runs along Z.
    private static double Ground(double x, double z)
    {
        if (x < 0) return .03 * z + .2 * Sin(x * .05);
        if (x < 400) return 10 + .28 * z + 4 * Sin(x * .04) * Sin(z * .05);
        if (x < 1000) return 30 + 26 * Clamp((Abs(x - Canyon) - Floor) / 13, 0, 1);
        return 2.6;
    }

    private static Strewn.Land Land(double x, double z) => new(x < 1000 ? new Color(.5f, .4f, .3f) : Colors.White, x < 0 ? 1 : 0, x is >= 0 and < 400 ? 1 : 0,
        x is >= 400 and < 1000 ? 1 : 0, x >= 1000 ? 1 : 0, .2f, (float)z, z is > 40 and < 60 ? 1 : 0, x >= 1000 ? 1 : 0, x >= 1200 ? 1 : 0, x >= 1200 ? 2.5f : -64, 1);

    private static LandmarkModel Model => new("nature");
    private static string[] Shapes(LandmarkModel model) => [.. model.Parts.Values.Where(part => part.Look == LandmarkModel.Look.Solid).Select(part => part.Name)];

    public Report Lie()
    {
        var shapes = Shapes(Model);
        bool Taken(double x, double z, float reach) => Sqrt((x - 200) * (x - 200) + z * z) < 60 + reach;
        var first = Strewn.Find(shapes, Area, Ground, Land, Taken);
        var again = Strewn.Find(shapes, Area, Ground, Land, Taken);
        // A replica may lay out the map in other pieces.
        var part = Strewn.Find(shapes, new(-100, -100, 400, 200), Ground, Land, Taken);
        var all = first.ToHashSet();
        int hollow = 0, taken = 0, tracks = 0, wide = 0, weeds = 0, foreign = 0;
        double line = 0;
        var kinds = new HashSet<string>();
        foreach (var piece in first)
        {
            var p = piece.Pose.Origin;
            string name = shapes[piece.Shape];
            kinds.Add(name);
            if (p.Y > Ground(p.X, p.Z) + .02) hollow++;
            if (Taken(p.X, p.Z, 0)) taken++;
            if (p.Z is > 41 and < 59) tracks++;
            if (name.StartsWith("lava", StringComparison.Ordinal) && p.X is < 0 or > 400) foreign++;
            // The middle of the canyon stays free for a machine.
            if (p.X is > 690 and < 710 && Abs(p.X - Canyon) < 2.2) wide++;
            if (!name.StartsWith("wrack", StringComparison.Ordinal)) continue;
            weeds++;
            line = Max(line, Abs(Ground(p.X, p.Z) - Sea.High));
        }
        return new()
        {
            ["pieces"] = first.Count, ["kinds"] = kinds.Count, ["shapes"] = shapes.Length, ["same"] = first.SequenceEqual(again), ["part"] = part.Count, ["lost"] = part.Count(piece => !all.Contains(piece)),
            ["hollow"] = hollow, ["taken"] = taken, ["tracks"] = tracks, ["middle"] = wide, ["foreign"] = foreign, ["weeds"] = weeds, ["line"] = line,
            ["missing"] = Strewn.Rules.SelectMany(rule => rule.Shapes).Count(name => !shapes.Contains(name))
        };
    }

    /// <summary>Batches come a few at a time around a camera and go once it has left.</summary>
    public Report Follow()
    {
        var strewn = new Strewn();
        strewn.Raise(Area, Ground, Land, (_, _, _) => false, new());
        // What was knocked about belongs to no square.
        int Hung() => strewn.FindChildren("*", "MultiMeshInstance3D", true, false).Count(node => node.GetParent() != strewn && !node.GetParent().IsQueuedForDeletion());
        var here = new Vector3(-500, 5, 0);
        int before = Hung(), missing = strewn.Look([here], 7), few = Hung(), turns = 0;
        while (missing > 0 && turns++ < 10000) missing = strewn.Look([here], 7);
        int near = Hung();
        strewn.Look([here, new(1300, 5, 0)]);
        int both = Hung();
        strewn.Look([new(9000, 5, 9000)]);
        int left = Hung();
        strewn.Free();
        return new() { ["before"] = before, ["few"] = few, ["missing"] = missing, ["near"] = near, ["both"] = both, ["left"] = left };
    }

    /// <summary>Whether the solid parts of each shape fill what is drawn and no more.</summary>
    public Report Fill()
    {
        var model = Model;
        var report = new Report();
        foreach (var group in model.Solids.GroupBy(solid => solid.Part))
        {
            var part = model.Parts[group.Key];
            double Depth(Vector3 p) => group.Min(solid =>
            {
                var q = (p - solid.At) * solid.Turn;
                return (double)(q - q.Clamp(-solid.Half, solid.Half)).Length() - solid.Radius;
            });
            // How deep the drawn points lie in the solids, and how far out the middle one is.
            // Many belong to splinters, which a wheel rolls over. No rider reaches the crown of a tree.
            var seen = part.Points.Where(p => p.Y is > .1f and < 2.6f).Select(Depth).Order().ToArray();
            report[group.Key] = new Vector2((float)seen[0], (float)seen[(int)(seen.Length * .5)]);
        }
        return report;
    }
}
