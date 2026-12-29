using Godot;
using System.Text;
using static System.Math;

namespace Slipcrest.Gameplay;

/// <summary>Metres along the same centerlines that cut the canyon survey.
/// Distances are horizontal, so climbing cannot move a gate past a rider.</summary>
internal sealed class SundialTrail
{
    internal static readonly SundialTrail[] All = Load();
    internal readonly string Name;
    internal readonly Vector2[] Path;
    internal readonly float[] Stations;
    internal readonly Rect2 Bounds;
    internal float Length => Stations[^1];
    internal Vector2 Start => Path[0];
    internal Vector2 End => Path[^1];

    private static SundialTrail[] Load()
    {
        var bytes = Godot.FileAccess.GetFileAsBytes("res://assets/sand/trails.bin");
        using var reader = new BinaryReader(new MemoryStream(bytes, false));
        if (Encoding.ASCII.GetString(reader.ReadBytes(4)) != "SC01" || reader.ReadInt32() != 13)
            throw new InvalidDataException("Invalid Sundial survey");
        var trails = new SundialTrail[13];
        for (int i = 0; i < trails.Length; i++) trails[i] = new SundialTrail(reader);
        return trails;
    }

    private SundialTrail(BinaryReader reader)
    {
        int count = reader.ReadInt32();
        if (count is < 2 or > 2048) throw new InvalidDataException("Invalid trail length");
        Name = Encoding.UTF8.GetString(reader.ReadBytes(reader.ReadUInt16()));
        Path = new Vector2[count];
        Stations = new float[count];
        for (int i = 0; i < count; i++)
        {
            var p = Path[i] = new Vector2(reader.ReadSingle(), reader.ReadSingle());
            if (!p.IsFinite()) throw new InvalidDataException(Name);
            Bounds = i == 0 ? new Rect2(p, default) : Bounds.Expand(p);
            if (i == 0) continue;
            float step = p.DistanceTo(Path[i - 1]);
            if (step is <= 0 or > 12) throw new InvalidDataException(Name);
            Stations[i] = Stations[i - 1] + step;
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

    internal static bool Clear(Vector2 point, float radius)
    {
        foreach (var trail in All)
        {
            if (!trail.Bounds.Grow(radius).HasPoint(point)) continue;
            trail.Project(point, 0, trail.Length, out float distance);
            if (distance < radius) return false;
        }
        return true;
    }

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
