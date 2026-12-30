using System.IO.Compression;
using System.Text;
using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.World;

/// <summary>A model from tools/landmarks: meshes with their simplified forms,
/// the solids a machine runs into and named points. kit.py writes the file.</summary>
internal sealed class LandmarkModel
{
    internal enum Seat : byte { Rigid, Draped, Lined, Cutting, Floor, Sea }
    internal enum Look : byte { Solid, Soft, Beam, Rock }

    internal sealed record Part(string Name, Seat Seat, Look Look, float Begin, float Range, Vector3[] Points, Vector3[] Normals,
        Vector2[] Metres, Vector2[] Wear, Color[] Shade, int[] Corners, (float Size, int[] Corners)[] Levels);

    /// <summary>A box grown by a radius. Without any half length it is a ball,
    /// and with one it is a capsule.</summary>
    internal readonly record struct Solid(string Part, Seat Seat, Vector3 At, Basis Turn, Vector3 Half, float Radius);

    internal readonly record struct Place(string Part, Vector2 At, float Yaw, float Scale, float Rise, float Lean, float Light);

    internal readonly Dictionary<string, Part> Parts = [];
    internal readonly Solid[] Solids;
    internal readonly Place[] Places;
    internal readonly Dictionary<string, (Vector3 At, Vector3 Toward)> Marks = [];
    // In the plan of the landmark, like everything else here.
    internal readonly Passage.Plan[] Bores;
    internal readonly Passage.Hole[] Holes;

    internal LandmarkModel(string name)
    {
        var packed = Godot.FileAccess.GetFileAsBytes($"res://assets/landmarks/{name}.bin");
        if (packed.Length < 8 || Encoding.ASCII.GetString(packed, 0, 4) != "SLM1") throw new InvalidDataException($"Invalid landmark {name}");
        var raw = new byte[BitConverter.ToInt32(packed, 4)];
        using (var stream = new ZLibStream(new MemoryStream(packed, 8, packed.Length - 8), CompressionMode.Decompress))
            stream.ReadExactly(raw);
        var read = new Reader(raw);
        for (int n = read.Int(); n > 0; n--)
        {
            var part = Shape(ref read);
            Parts.Add(part.Name, part);
        }
        Solids = new Solid[read.Int()];
        for (int i = 0; i < Solids.Length; i++)
        {
            string part = read.Text();
            var seat = (Seat)read.Byte();
            Vector3 at = read.Point(), x = read.Point(), y = read.Point(), z = read.Point();
            Solids[i] = new(part, seat, at, new Basis(x, y, z), read.Point(), read.Float());
        }
        Places = new Place[read.Int()];
        for (int i = 0; i < Places.Length; i++)
            Places[i] = new(read.Text(), new(read.Float(), read.Float()), read.Float(), read.Float(), read.Float(), read.Float(), read.Float());
        for (int n = read.Int(); n > 0; n--) Marks.Add(read.Text(), (read.Point(), read.Point()));
        Bores = new Passage.Plan[read.Int()];
        for (int i = 0; i < Bores.Length; i++)
        {
            string bore = read.Text();
            var (first, last) = ((Passage.End)read.Byte(), (Passage.End)read.Byte());
            var line = new Passage.Station[read.Int()];
            for (int k = 0; k < line.Length; k++) line[k] = new(read.Float(), read.Float(), read.Float(), read.Float(), read.Float(), read.Float());
            var relief = read.Plane(((line.Length - 1) * Passage.Along + 1) * (Passage.Across + 1), 2);
            Bores[i] = new(bore, line, first, last, Array.ConvertAll(relief, value => (short)value / 1000f));
        }
        Holes = new Passage.Hole[read.Int()];
        for (int i = 0; i < Holes.Length; i++)
            Holes[i] = new(read.Float(), read.Float(), read.Float(), read.Float(), read.Float(), read.Float(), read.Float(), read.Float());
    }

    private static Part Shape(ref Reader read)
    {
        string name = read.Text();
        var seat = (Seat)read.Byte();
        var look = (Look)read.Byte();
        float begin = read.Float(), range = read.Float();
        Vector3 low = read.Point(), span = read.Point() / 65535;
        Vector2 start = new(read.Float(), read.Float()), wide = new Vector2(read.Float(), read.Float()) / 65535;
        int count = read.Int(), corners = read.Int();
        int[] x = read.Plane(count, 2), y = read.Plane(count, 2), z = read.Plane(count, 2), u = read.Plane(count, 2), v = read.Plane(count, 2);
        int[] a = read.Plane(count, 1), b = read.Plane(count, 1), kind = read.Plane(count, 1), age = read.Plane(count, 1);
        int[] red = read.Plane(count, 1), green = read.Plane(count, 1), blue = read.Plane(count, 1), open = read.Plane(count, 1);
        var points = new Vector3[count];
        var normals = new Vector3[count];
        var metres = new Vector2[count];
        var wear = new Vector2[count];
        var shade = new Color[count];
        for (int i = 0; i < count; i++)
        {
            points[i] = low + new Vector3(x[i], y[i], z[i]) * span;
            normals[i] = Octahedron((a[i] - 128) / 127f, (b[i] - 128) / 127f);
            metres[i] = start + new Vector2(u[i], v[i]) * wide;
            wear[i] = new(kind[i], age[i] / 255f);
            shade[i] = new(red[i] / 255f, green[i] / 255f, blue[i] / 255f, open[i] / 255f);
        }
        var index = read.Corners(corners);
        var levels = new (float, int[])[read.Int()];
        for (int i = 0; i < levels.Length; i++)
        {
            float size = read.Float();
            levels[i] = (size, read.Corners(read.Int()));
        }
        return new(name, seat, look, begin, range, points, normals, metres, wear, shade, index, levels);
    }

    private static Vector3 Octahedron(float x, float y)
    {
        float z = 1 - Math.Abs(x) - Math.Abs(y), t = Math.Max(-z, 0);
        return new Vector3(x - (x >= 0 ? t : -t), y - (y >= 0 ? t : -t), z).Normalized();
    }

    internal static ArrayMesh Mesh(Part part)
    {
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Godot.Mesh.ArrayType.Max);
        arrays[(int)Godot.Mesh.ArrayType.Vertex] = part.Points;
        arrays[(int)Godot.Mesh.ArrayType.Normal] = part.Normals;
        arrays[(int)Godot.Mesh.ArrayType.TexUV] = part.Metres;
        arrays[(int)Godot.Mesh.ArrayType.TexUV2] = part.Wear;
        arrays[(int)Godot.Mesh.ArrayType.Color] = part.Shade;
        arrays[(int)Godot.Mesh.ArrayType.Index] = part.Corners;
        using var levels = new Godot.Collections.Dictionary();
        foreach (var (size, corners) in part.Levels) levels[size] = corners;
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Godot.Mesh.PrimitiveType.Triangles, arrays, lods: levels);
        return mesh;
    }

    /// <summary>A plainer form of a part that only casts its shadow.</summary>
    internal static ArrayMesh Shadow(Part part)
    {
        int first = Array.FindIndex(part.Levels, level => level.Size >= .03f);
        if (first < 0) first = part.Levels.Length - 1;
        var corners = first < 0 ? part.Corners : part.Levels[first].Corners;
        var used = corners.Distinct().Order().ToArray();
        var renamed = new int[part.Points.Length];
        for (int i = 0; i < used.Length; i++) renamed[used[i]] = i;
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Godot.Mesh.ArrayType.Max);
        arrays[(int)Godot.Mesh.ArrayType.Vertex] = Array.ConvertAll(used, i => part.Points[i]);
        arrays[(int)Godot.Mesh.ArrayType.Index] = Array.ConvertAll(corners, i => renamed[i]);
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Godot.Mesh.PrimitiveType.Triangles, arrays);
        return mesh;
    }

    // Columns are stored as differences, one plane per byte.
    private ref struct Reader(byte[] data)
    {
        private int _at;
        internal byte Byte() => data[_at++];
        internal int Int() => BitConverter.ToInt32(data, (_at += 4) - 4);
        internal float Float() => BitConverter.ToSingle(data, (_at += 4) - 4);
        internal Vector3 Point() => new(Float(), Float(), Float());

        internal string Text()
        {
            int length = Byte();
            return Encoding.ASCII.GetString(data, (_at += length) - length, length);
        }

        internal int[] Plane(int count, int wide)
        {
            var values = new int[count];
            int last = 0, mask = wide == 4 ? -1 : (1 << 8 * wide) - 1;
            for (int i = 0; i < count; i++)
            {
                int step = 0;
                for (int k = 0; k < wide; k++) step |= data[_at + i + k * count] << 8 * k;
                values[i] = last = last + step & mask;
            }
            _at += count * wide;
            return values;
        }

        internal int[] Corners(int count)
        {
            var rows = Plane(count, 4);
            var corners = new int[count];
            for (int i = 0, n = count / 3; i < count; i++) corners[i] = rows[i / 3 + i % 3 * n];
            return corners;
        }
    }
}
