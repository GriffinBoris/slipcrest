using Godot;
using Slipcrest.Runtime;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Rendering.Effects;

/// <summary>The grains and threads of sand that a gale drives past one camera. All of it
/// happens in storm_grains.gdshader from the wind and the clock of the ride, so nothing
/// is simulated, sent or recorded.</summary>
internal sealed partial class StormGrains : MultiMeshInstance3D
{
    // As in the shader: grains close by, grains farther off and threads over the ground.
    private const int Grains = 2560 + 6144 + 2048, Turns = 128;
    private static readonly StringName Pace = "pace", Body = "body";
    private static ArrayMesh? _streaks;
    private readonly ShaderMaterial _material = WheelSpray.Material("storm_grains", 121);
    private Vector3 _last, _pace;
    private double _clock = double.NaN;

    // Godot needs a constructor without arguments.
    public StormGrains() : this(1) { }

    /// <summary>Priority 121 puts them before the wall of the storm, which is drawn over the finished scene.</summary>
    internal StormGrains(uint layer)
    {
        Layers = layer;
        CastShadow = ShadowCastingSetting.Off;
        CustomAabb = new(Vector3.One * -50000, Vector3.One * 100000);
        MaterialOverride = _material;
        Visible = false;
        Multimesh = new MultiMesh { TransformFormat = MultiMesh.TransformFormatEnum.Transform3D, Mesh = Streaks(), InstanceCount = Grains / Turns };
        for (int i = 0; i < Multimesh.InstanceCount; i++) Multimesh.SetInstanceTransform(i, Transform3D.Identity);
    }

    private static ArrayMesh Streaks()
    {
        if (_streaks != null) return _streaks;
        var points = new Vector3[4 * Turns];
        var ends = new Vector2[points.Length];
        var turns = new Vector2[points.Length];
        var indices = new List<int>();
        for (int i = 0; i < points.Length; i++)
        {
            ends[i] = new(i & 1, i >> 1 & 1);
            points[i] = new(ends[i].X, ends[i].Y, 0);
            turns[i] = new(i / 4 + .5f, 0);
            if (i % 4 == 0) indices.AddRange([i, i + 1, i + 3, i, i + 3, i + 2]);
        }
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points;
        arrays[(int)Mesh.ArrayType.TexUV] = ends;
        arrays[(int)Mesh.ArrayType.TexUV2] = turns;
        arrays[(int)Mesh.ArrayType.Index] = indices.ToArray();
        _streaks = new ArrayMesh();
        _streaks.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return _streaks;
    }

    internal void Climate(int index) => _material.SetShaderParameter("climate", index);

    /// <summary>At is the machine that the camera follows. Its pace comes from the clock
    /// that is shown, so it holds in a pause and is right in a replay.</summary>
    internal void Follow(SandSimulation sand, Vector3 at)
    {
        double clock = DesertSky.Clock, step = clock - _clock;
        if (step != 0)
        {
            var pace = (at - _last) / (float)step;
            bool goes = step is > 0 and < .25 && pace.LengthSquared() < 6400;
            _pace = goes ? _pace.Lerp(pace, .35f) : Vector3.Zero;
            (_last, _clock) = (at, clock);
        }
        Visible = sand.Storm || sand.FrontAt(clock).Live;
        if (!Visible) return;
        _material.SetShaderParameter(Pace, _pace);
        _material.SetShaderParameter(Body, at + Vector3.Up * .3f);
    }
}
