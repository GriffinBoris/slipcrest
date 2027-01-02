using Godot;
using System.Runtime.InteropServices;
using static System.Math;

namespace Slipcrest.Gameplay;

/// <summary>The worn tracks between places, from tools/island/bake.py. Distances
/// are horizontal, so climbing cannot move a gate past a rider.</summary>
internal sealed class Trail
{
    // The first ones in the order of the survey, then those of Later. The rest is only worn into the ground.
    private static readonly string[] Names =
    [
        "Calloway Climb", "Crest Line", "Lake Road", "Mesa Gate", "Slot Run", "South Dunes", "Beach Run South",
        "Cinder Road", "Salt Road", "Mill Track", "Lava Track", "Rim Road", "Cove Drop", "Fern Descent", "Fern Road",
        "Heron Trail", "North Shore", "Spit Road", "Beach Run North", "Ridge Climb", "Battery Road", "Crater Edge", "Pit Loop", "Drowned Road",
        "Salt Descent", "Ridge Trail", "Haul Road", "Tamarind Road", "Mine Road", "Broken Pines"
    ];
    private static readonly int[] Later = [37, 39, 41, 49, 53, 55];
    internal static readonly Trail[] All = Load();
    internal readonly string Name;
    internal readonly Vector2[] Path;
    internal readonly float[] Stations;
    internal readonly Rect2 Bounds;
    internal float Length => Stations[^1];
    internal Vector2 Start => Path[0];
    internal Vector2 End => Path[^1];

    private static Trail[] Load()
    {
        var bytes = Godot.FileAccess.GetFileAsBytes("res://assets/island/tracks.bin").AsSpan();
        if (bytes.Length < 8) throw new InvalidDataException("Missing track survey. Run python3 tools/island/bake.py");
        var counts = MemoryMarshal.Cast<byte, int>(bytes);
        var points = MemoryMarshal.Cast<byte, Vector3>(bytes[(4 * (1 + counts[0]))..]);
        // The room beacon has a bit for each of them.
        var trails = new Trail[Min(Names.Length, TrailBook.Most)];
        int first = Names.Length - Later.Length;
        for (int i = 0, at = 0; i < counts[0]; at += counts[++i])
        {
            int id = i < first ? i : Array.IndexOf(Later, i) is >= 0 and var later ? first + later : -1;
            if (id >= 0) trails[id] = new(Names[id], points.Slice(at, counts[1 + i]));
        }
        return trails;
    }

    private Trail(string name, ReadOnlySpan<Vector3> points)
    {
        // The survey has a point every two metres and stores X, Z and height.
        const int step = 3;
        Name = name;
        Path = new Vector2[(points.Length - 2) / step + 2];
        Stations = new float[Path.Length];
        for (int i = 0; i < Path.Length; i++)
        {
            var point = points[Min(i * step, points.Length - 1)];
            var p = Path[i] = new(point.X, point.Y);
            Bounds = i == 0 ? new Rect2(p, default) : Bounds.Expand(p);
            if (i > 0) Stations[i] = Stations[i - 1] + p.DistanceTo(Path[i - 1]);
        }
    }

    private int Segment(float station)
    {
        int i = Array.BinarySearch(Stations, station);
        return Clamp(i < 0 ? ~i - 1 : i, 0, Path.Length - 2);
    }

    internal Vector2 At(float station)
    {
        if (station <= 0) return Start;
        if (station >= Length) return End;
        int i = Segment(station);
        float span = Stations[i + 1] - Stations[i];
        return Path[i].Lerp(Path[i + 1], (station - Stations[i]) / span);
    }

    internal Vector2 Forward(float station) => At(station - 4).DirectionTo(At(station + 4));

    // Restrict projection to a rider's current stretch. Passing a second
    // hairpin or the far side of a loop cannot skip the intervening trail.
    internal float Project(Vector2 p, float from, float to, out float distance)
    {
        int last = Segment(to);
        float square = float.PositiveInfinity, result = 0;
        for (int i = Segment(from); i <= last; i++)
        {
            var edge = Path[i + 1] - Path[i];
            var delta = p - Path[i];
            float t = Clamp(delta.Dot(edge) / edge.LengthSquared(), 0, 1);
            float d = (delta - t * edge).LengthSquared();
            if (d >= square) continue;
            square = d;
            result = Mathf.Lerp(Stations[i], Stations[i + 1], t);
        }
        distance = MathF.Sqrt(square);
        return result;
    }
}
