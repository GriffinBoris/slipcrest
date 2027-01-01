using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Rendering.Terrain;

/// <summary>Short grass and leaf litter near each camera. The shader places
/// every plant on the shared survey, so this only supplies a disc of cells.
/// Each has a few painted tufts, and close up single blades and leaves too.
/// Two wider grids carry the tufts on. All are smaller and thinner in the lower
/// quality.</summary>
internal sealed class Turf
{
    private const int Close = 12, Radius = 36, Lean = 26, Tufts = 3;
    private const float Spacing = .35f, Far = Radius * 4 * Spacing;
    private static readonly StringName Reach = "reach", Ring = "ring";
    private static MultiMesh? _close, _ring, _sparse;
    private readonly MultiMeshInstance3D _near, _far;
    private readonly ShaderMaterial _material;
    private bool _lean;

    internal Turf(Runtime.GroundMesh parent, ShaderMaterial material)
    {
        _material = material;
        _near = View(parent, _close ??= Cells(6, 12, (0, Close, 1)));
        _far = View(parent, _ring ??= Rings(Radius, Tufts));
    }

    private MultiMeshInstance3D View(Runtime.GroundMesh parent, MultiMesh cells)
    {
        var view = new MultiMeshInstance3D
        {
            Layers = parent.Layers,
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
            CustomAabb = new Aabb(new(-Far, -160, -Far), new(2 * Far, 580, 2 * Far)),   // From the sea floor to the highest peak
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
        _far.Multimesh = lean ? _sparse ??= Rings(Lean, 1) : _ring;
        _material.SetShaderParameter(Ring, lean ? 1f : Tufts);
        _material.SetShaderParameter(Reach, lean ? 9f : 12.5f);
    }

    // The same survey decides the cover in the shader, with a little margin here.
    private static bool Grows(float x, float z)
    {
        for (int i = 0; i < 25; i++)
        {
            var (sin, cos) = MathF.SinCos(i * MathF.PI / 4);
            float away = i == 24 ? 0 : i < 8 ? 10 : i < 16 ? 25 : 50;
            double u = x + away * cos, v = z + away * sin;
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

    // The first grid goes on from the close cells. Each wider one begins where the tufts of the one
    // before it start to go.
    private static MultiMesh Rings(int radius, int tufts) => Cells(tufts, 0, (Close, radius, 1), (radius / 4, radius, 2), (radius / 4, radius, 4));

    private static MultiMesh Cells(int tufts, int blades, params ReadOnlySpan<(int Inner, int Outer, int Grid)> sets)
    {
        var offsets = new List<Vector3I>();
        foreach (var (inner, outer, grid) in sets)
            for (int z = -outer; z <= outer; z++)
                for (int x = -outer; x <= outer; x++)
                    if (x * x + z * z <= outer * outer && (inner == 0 || x * x + z * z > inner * inner)) offsets.Add(new(x, z, grid));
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
            cells.SetInstanceCustomData(i, new(offsets[i].X, offsets[i].Y, offsets[i].Z, 0));
        }
        return cells;
    }
}
