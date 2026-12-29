using Godot;
using static System.Math;

namespace Slipcrest.World;

/// <summary>Read the same front faces as the display mesh. A patch has
/// metre coordinates in world space and a compact index over X and Y.
/// The shelves are long in X, with multiple returns possible in Z.</summary>
internal static class BluffField
{
    internal const string Directory = "res://assets/ground/bluffs/";
    private static readonly Lazy<PackedScene> Source = new(() => GD.Load<PackedScene>(Directory + "breakers.glb"));
    private static Patch[]? _patches;

    // The terrain scene is created on the main thread before riding.
    // Compile collision data from that instance during load so a driver's
    // first approach never builds a spatial index in the physics step.
    internal static Node3D Landforms()
    {
        var models = Source.Value.Instantiate<Node3D>();
        if (_patches != null) return models;
        var patches = new List<Patch>();
        foreach (var child in models.GetChildren())
            if (child is MeshInstance3D model) patches.Add(new Patch(model));
        _patches = patches.ToArray();
        return models;
    }

    private static Patch[] Surfaces
    {
        get
        {
            // The headless simulator has no display instance.
            if (_patches == null) Landforms().Free();
            return _patches!;
        }
    }

    internal static int Count => Surfaces.Length;

    internal static bool Near(Vector3 p) =>
        p.Z is < -2190 and > -2890 && Abs(p.X) is > 365 and < 949 && p.Y is > -21 and < 49;

    internal static bool Clear(Vector3 point, float radius)
    {
        if (!Near(point)) return true;
        var probe = new SurfaceProbe(point, Vector3.Forward, 0, radius, default, float.NaN);
        Contact(ref probe);
        return probe.Hit.W == 0;
    }

    internal static void Contact(ref SurfaceProbe probe)
    {
        Vector3 p = probe.Center, extent = probe.Extent;
        var box = new Aabb(p - extent, 2 * extent);
        foreach (var patch in Surfaces)
            if (patch.Bounds.Intersects(box)) patch.Test(ref probe, box);
    }

    private sealed class Patch
    {
        private const float Step = 3;
        internal readonly Aabb Bounds;
        private readonly Vector3[] _points;
        private readonly int[] _corners;
        private readonly int[] _offset;
        private readonly int[] _faces = null!;
        private readonly int _columns, _rows;

        internal Patch(MeshInstance3D model)
        {
            using var arrays = model.Mesh.SurfaceGetArrays(0);
            _points = arrays[(int)Mesh.ArrayType.Vertex].AsVector3Array();
            _corners = arrays[(int)Mesh.ArrayType.Index].AsInt32Array();
            var transform = model.Transform;
            Bounds = transform * model.Mesh.GetAabb();
            for (int i = 0; i < _points.Length; ++i) _points[i] = transform * _points[i];
            _columns = Mathf.FloorToInt(Bounds.Size.X / Step) + 1;
            _rows = Mathf.FloorToInt(Bounds.Size.Y / Step) + 1;
            _offset = new int[_columns * _rows + 1];

            // Counting sort keeps the cell lists contiguous in memory,
            // with the same face order after a cold load or a replay.
            for (int pass = 0; pass < 2; ++pass)
            {
                for (int f = 0; f < _corners.Length; f += 3)
                {
                    var a = _points[_corners[f]];
                    var b = _points[_corners[f + 1]];
                    var c = _points[_corners[f + 2]];
                    var low = Cell(a.Min(b).Min(c));
                    var high = Cell(a.Max(b).Max(c));
                    for (int y = low.Y; y <= high.Y; y++)
                        for (int x = low.X; x <= high.X; x++)
                        {
                            int k = y * _columns + x;
                            if (pass == 0) ++_offset[k];
                            else _faces[--_offset[k]] = f;
                        }
                }
                if (pass == 0)
                {
                    for (int i = 1; i < _offset.Length; ++i) _offset[i] += _offset[i - 1];
                    _faces = new int[_offset[^1]];
                }
            }
        }

        private Vector2I Cell(Vector3 p) => new(
            Clamp((int)((p.X - Bounds.Position.X) / Step), 0, _columns - 1),
            Clamp((int)((p.Y - Bounds.Position.Y) / Step), 0, _rows - 1));

        internal void Test(ref SurfaceProbe probe, Aabb box)
        {
            var low = Cell(box.Position);
            var high = Cell(box.End);
            for (int y = low.Y; y <= high.Y; ++y)
                for (int x = low.X; x <= high.X; ++x)
                {
                    int k = y * _columns + x;
                    int end = _offset[k + 1];
                    for (int j = _offset[k]; j < end; ++j)
                    {
                        int f = _faces[j];
                        var a = _points[_corners[f]];
                        var b = _points[_corners[f + 1]];
                        var c = _points[_corners[f + 2]];
                        if (Max(Max(a.Z, b.Z), c.Z) < box.Position.Z || Min(Min(a.Z, b.Z), c.Z) > box.End.Z) continue;
                        probe.Face(a, b, c);
                    }
                }
        }
    }
}
