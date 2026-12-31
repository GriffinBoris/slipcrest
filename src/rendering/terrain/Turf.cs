using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Rendering.Terrain;

/// <summary>Short grass and leaf litter near each camera. The shader places
/// every plant on the shared survey, so this only supplies a disc of cells.
/// Each has a few painted tufts, and close up single blades and leaves too.
/// The ring around them is smaller and thinner in the lower quality.</summary>
internal sealed class Turf
{
    private const int Close = 12, Radius = 44, Lean = 26, Tufts = 3;
    private static readonly StringName Reach = "reach", Ring = "ring";
    private static MultiMesh? _close, _ring, _sparse;
    private readonly MultiMeshInstance3D _near, _far;
    private readonly ShaderMaterial _material;
    private bool _lean;

    internal Turf(Runtime.GroundMesh parent, ShaderMaterial material)
    {
        _material = material;
        _near = View(parent, _close ??= Cells(0, Close, 6, 12));
        _far = View(parent, _ring ??= Cells(Close, Radius, Tufts, 0));
    }

    private MultiMeshInstance3D View(Runtime.GroundMesh parent, MultiMesh cells)
    {
        var view = new MultiMeshInstance3D
        {
            Layers = parent.Layers,
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
            CustomAabb = new Aabb(new(-20, -110, -20), new(40, 220, 40)),
            Multimesh = cells,
            MaterialOverride = _material,
            Visible = false
        };
        parent.AddChild(view);
        return view;
    }

    internal void Sync(float x, float z, bool lean)
    {
        bool wooded = Grows(x, z);
        if (_near.Visible != wooded) _near.Visible = wooded;
        if (_far.Visible != wooded) _far.Visible = wooded;
        if (lean == _lean) return;
        _lean = lean;
        _far.Multimesh = lean ? _sparse ??= Cells(Close, Lean, 1, 0) : _ring;
        _material.SetShaderParameter(Ring, lean ? 1f : Tufts);
        _material.SetShaderParameter(Reach, lean ? 9f : 15.3f);
    }

    // The same survey decides the cover in the shader, with a little margin here.
    private static bool Grows(float x, float z)
    {
        for (int i = 0; i < 9; i++)
        {
            var (sin, cos) = i == 8 ? (0, 0) : MathF.SinCos(i * MathF.PI / 4);
            double u = x + 10 * cos, v = z + 10 * sin;
            if (Island.Share(u, v, Soil.Turf) + Island.Share(u, v, Soil.Litter) > .08) return true;
        }
        return false;
    }

    // X runs across a plant, Y along it and Z names it in its cell. Painted
    // tufts are squares with a negative name.
    private static ArrayMesh Tuft(int tufts, int blades)
    {
        var points = new Vector3[tufts * 4 + blades * 5];
        var index = new int[tufts * 6 + blades * 9];
        ReadOnlySpan<int> corners = [0, 1, 2, 2, 1, 3, 2, 3, 4];
        for (int i = 0; i < tufts + blades; i++)
        {
            bool blade = i >= tufts;
            int p = blade ? tufts * 4 + (i - tufts) * 5 : i * 4, n = blade ? tufts * 6 + (i - tufts) * 9 : i * 6;
            int id = blade ? i - tufts : -1 - i;
            for (int j = 0; j < 4; j++) points[p + j] = new(j % 2 * 2 - 1, j / 2 * (blade ? .55f : 1), id);
            if (blade) points[p + 4] = new(0, 1, id);
            for (int j = 0; j < (blade ? 9 : 6); j++) index[n + j] = p + corners[j];
        }
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points;
        arrays[(int)Mesh.ArrayType.Index] = index;
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return mesh;
    }

    private static MultiMesh Cells(int inner, int outer, int tufts, int blades)
    {
        var offsets = new List<Vector2I>();
        for (int z = -outer; z <= outer; z++)
            for (int x = -outer; x <= outer; x++)
                if (x * x + z * z <= outer * outer && (inner == 0 || x * x + z * z > inner * inner)) offsets.Add(new(x, z));
        var cells = new MultiMesh
        {
            TransformFormat = MultiMesh.TransformFormatEnum.Transform3D,
            UseCustomData = true,
            Mesh = Tuft(tufts, blades),
            InstanceCount = offsets.Count
        };
        for (int i = 0; i < offsets.Count; i++)
        {
            cells.SetInstanceTransform(i, Transform3D.Identity);
            cells.SetInstanceCustomData(i, new(offsets[i].X, offsets[i].Y, inner > 0 ? 1 : 0, 0));
        }
        return cells;
    }
}
