using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.World;

/// <summary>The water and the steam over the geyser field. Steam rises wherever the
/// survey has a hot pool or wet black gravel there, and both follow the clock of the
/// ride.</summary>
internal partial class GeyserField : Node3D
{
    private const int Puffs = 7;
    private static readonly Rect2 Field = new(-1180, 940, 200, 210);
    private readonly (Vent Vent, MultiMeshInstance3D Water, ShaderMaterial Paint)[] _vents = new (Vent, MultiMeshInstance3D, ShaderMaterial)[Geyser.Vents.Length];
    private readonly ShaderMaterial _steam = Paint("steam", 3);

    private static ShaderMaterial Paint(string shader, int order) => new() { Shader = GD.Load<Shader>($"res://shaders/{shader}.gdshader"), RenderPriority = order };

    private static Vector3 Ground(Vector2 at) => new(at.X, (float)Island.Height(at.X, at.Y), at.Y);

    public override void _Ready()
    {
        for (int i = 0; i < _vents.Length; i++)
        {
            var vent = Geyser.Vents[i];
            float high = (float)vent.High;
            var paint = Paint("geyser", 2);
            paint.SetShaderParameter("high", high);
            paint.SetShaderParameter("wide", (float)vent.Wide);
            paint.SetShaderParameter("lasts", (float)vent.Lasts);
            var water = Billows(i == 0 ? 320 : 26, paint, new(-high, -2, -high, 2 * high, 2 * high, 2 * high));
            water.Position = Ground(vent.At);
            _vents[i] = (vent, water, paint);
        }
        Rise();
    }

    // One batch for all steam. Every spot has a few puffs on their way.
    private void Rise()
    {
        var spots = new List<(Vector2 At, Color Kind)>();
        var random = new Random(7);
        foreach (var vent in Geyser.Vents)
            for (int i = vent.High > 10 ? 5 : 1; i > 0; i--) spots.Add((vent.At, new(vent.High > 10 ? 1.6f : .7f, vent.High > 10 ? 2.4f : .5f, vent.High > 10 ? 1 : 0)));
        for (float x = Field.Position.X; x < Field.End.X; x += 5)
            for (float z = Field.Position.Y; z < Field.End.Y; z += 5)
            {
                var at = new Vector2(x + 4 * random.NextSingle(), z + 4 * random.NextSingle());
                float draw = random.NextSingle();
                if (Island.Standing(at.X, at.Y) > Island.Height(at.X, at.Y)) { if (draw < .5f) spots.Add((at, new(1, 2, 0))); }
                else if (Island.Moisture(at.X, at.Y) > .7 && draw < .02f) spots.Add((at, new(.45f, .4f, 0)));
            }
        var steam = Billows(spots.Count * Puffs, _steam, new(Field.Position.X - 60, 60, Field.Position.Y - 60, Field.Size.X + 120, 160, Field.Size.Y + 120), true);
        for (int i = 0; i < spots.Count * Puffs; i++)
        {
            steam.Multimesh.SetInstanceTransform(i, new(Basis.Identity, Ground(spots[i / Puffs].At)));
            steam.Multimesh.SetInstanceCustomData(i, spots[i / Puffs].Kind);
        }
    }

    // The shader moves them, so they need a box of their own to be seen by.
    private MultiMeshInstance3D Billows(int count, Material paint, Aabb room, bool kinds = false)
    {
        var mesh = new MultiMesh { TransformFormat = MultiMesh.TransformFormatEnum.Transform3D, UseCustomData = kinds, Mesh = new QuadMesh { Size = Vector2.One * 2 }, InstanceCount = count };
        for (int i = 0; i < count; i++) mesh.SetInstanceTransform(i, Transform3D.Identity);
        var node = new MultiMeshInstance3D { Multimesh = mesh, MaterialOverride = paint, CustomAabb = room, CastShadow = GeometryInstance3D.ShadowCastingSetting.Off, VisibilityRangeEnd = 1800 };
        AddChild(node);
        return node;
    }

    /// <summary>What every rider sees at this moment of the shared clock.</summary>
    internal void Animate(double clock)
    {
        foreach (var (vent, water, paint) in _vents)
        {
            double since = Geyser.Since(vent, clock);
            // The last water still has to come down.
            water.Visible = since > -10 && since < vent.Lasts + 5;
            paint.SetShaderParameter("since", (float)since);
        }
        ref readonly var great = ref Geyser.Vents[0];
        _steam.SetShaderParameter("boil", (float)Geyser.Boil(great, Geyser.Since(great, clock)));
        _steam.SetShaderParameter("clock", (float)(clock % 3600));
    }
}
