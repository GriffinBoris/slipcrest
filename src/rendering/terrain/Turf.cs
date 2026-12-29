using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Rendering.Terrain;

/// <summary>Short grass and leaf litter near each camera. The shader places
/// every blade on the shared survey, so this only supplies a disc of cells,
/// dense close up and thinner in the ring beyond. Lower quality has no ring.</summary>
internal sealed class Turf
{
    private const int Radius = 36, Close = 15, Blades = 17, Sparse = 5;
    private static readonly StringName Reach = "reach";
    private static MultiMesh? _close, _ring;
    private readonly MultiMeshInstance3D _near, _far;
    private readonly ShaderMaterial _material;
    private bool _lean;

    internal Turf(Runtime.GroundMesh parent, ShaderMaterial material)
    {
        _material = material;
        _near = View(parent, _close ??= Cells(0, Close, Blades));
        _far = View(parent, _ring ??= Cells(Close, Radius, Sparse));
    }

    private MultiMeshInstance3D View(Runtime.GroundMesh parent, MultiMesh cells)
    {
        var view = new MultiMeshInstance3D
        {
            Layers = parent.Layers,
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
            CustomAabb = new Aabb(new(-17, -110, -17), new(34, 220, 34)),
            Multimesh = cells,
            MaterialOverride = _material,
            Visible = false
        };
        parent.AddChild(view);
        return view;
    }

    internal void Sync(float x, float z, bool lean)
    {
        bool wooded = z is < -1880 and > -2800 && Grows(x, z);
        if (_near.Visible != wooded) _near.Visible = wooded;
        bool ring = wooded && !lean;
        if (_far.Visible != ring) _far.Visible = ring;
        if (lean == _lean) return;
        _lean = lean;
        _material.SetShaderParameter(Reach, lean ? 5.2f : 12.7f);
    }

    // The same survey decides the cover in the shader, with a little margin here.
    private static bool Grows(float x, float z)
    {
        if (Coast.Sample(x, z).X > -.14f) return true;
        for (int i = 0; i < 8; i++)
        {
            var (sin, cos) = MathF.SinCos(i * MathF.PI / 4);
            if (Coast.Sample(x + 10 * cos, z + 10 * sin).X > -.14f) return true;
        }
        return false;
    }

    // X runs across a blade, Y along it and Z names the blade in its cell.
    private static ArrayMesh Tuft(int blades)
    {
        var points = new Vector3[blades * 5];
        var index = new int[blades * 9];
        ReadOnlySpan<int> corners = [0, 1, 2, 2, 1, 3, 2, 3, 4];
        for (int i = 0; i < blades; i++)
        {
            points[i * 5] = new(-1, 0, i);
            points[i * 5 + 1] = new(1, 0, i);
            points[i * 5 + 2] = new(-1, .55f, i);
            points[i * 5 + 3] = new(1, .55f, i);
            points[i * 5 + 4] = new(0, 1, i);
            for (int j = 0; j < 9; j++) index[i * 9 + j] = i * 5 + corners[j];
        }
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points;
        arrays[(int)Mesh.ArrayType.Index] = index;
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return mesh;
    }

    private static MultiMesh Cells(int inner, int outer, int blades)
    {
        var offsets = new List<Vector2I>();
        for (int z = -outer; z <= outer; z++)
            for (int x = -outer; x <= outer; x++)
                if (x * x + z * z <= outer * outer && (inner == 0 || x * x + z * z > inner * inner)) offsets.Add(new(x, z));
        var cells = new MultiMesh
        {
            TransformFormat = MultiMesh.TransformFormatEnum.Transform3D,
            UseCustomData = true,
            Mesh = Tuft(blades),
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
