using Godot;
using Slipcrest.Rendering.Effects;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.World;

/// <summary>The water and the steam over the geyser field. Steam rises wherever the
/// survey has a hot pool or wet black gravel there, and both follow the clock of the
/// ride.</summary>
internal partial class GeyserField : Node3D
{
    // Steam clouds on their way over each spot, and single drops with each body of water.
    private const int Puffs = 5, Drops = 9;
    private static readonly Rect2 Field = new(-1180, 940, 200, 210);
    private readonly (Vent Vent, GeometryInstance3D Water, GeometryInstance3D Dome)[] _vents = new (Vent, GeometryInstance3D, GeometryInstance3D)[Geyser.Vents.Length];
    private readonly Vector3[] _riders = new Vector3[4];
    private readonly ShaderMaterial _steam = Paint("steam", 2), _cloud = Paint("steam", 3);

    private static ShaderMaterial Paint(string shader, int order) => new() { Shader = GD.Load<Shader>($"res://shaders/{shader}.gdshader"), RenderPriority = order };

    private static Vector3 Ground(Vector2 at) => new(at.X, (float)Island.Height(at.X, at.Y), at.Y);

    public override void _Ready()
    {
        var parcel = StormGrains.Quads(1 + Drops);
        var mouth = new SphereMesh { IsHemisphere = true, Radius = 1, Height = 1, RadialSegments = 40, Rings = 12 };
        for (int i = 0; i < _vents.Length; i++)
        {
            var vent = Geyser.Vents[i];
            float high = (float)vent.High;
            var water = Batch(parcel, i == 0 ? 480 : 120, Paint("geyser", 3), new(-high, -2, -high, 2 * high, 2 * high, 2 * high));
            var dome = new MeshInstance3D { Mesh = mouth, MaterialOverride = Paint("boil", 2), CustomAabb = new(-3, -1, -3, 6, 4, 6), CastShadow = GeometryInstance3D.ShadowCastingSetting.Off, VisibilityRangeEnd = 300 };
            AddChild(dome);
            foreach (var part in new GeometryInstance3D[] { water, dome })
            {
                var paint = (ShaderMaterial)part.MaterialOverride;
                paint.SetShaderParameter("high", high);
                paint.SetShaderParameter("wide", (float)vent.Wide);
                paint.SetShaderParameter("lasts", (float)vent.Lasts);
                part.Position = Ground(vent.At);
            }
            _vents[i] = (vent, water, dome);
        }
        Rise();
    }

    private void Rise()
    {
        var card = StormGrains.Quads(1);
        var folds = GD.Load<Texture2D>("res://assets/sky/billow.png");
        _steam.SetShaderParameter("billow", folds);
        _cloud.SetShaderParameter("billow", folds);
        ref readonly var great = ref Geyser.Vents[0];
        _cloud.SetShaderParameter("high", (float)great.High);
        _cloud.SetShaderParameter("lasts", (float)great.Lasts);
        // Its middle lies downwind, so whoever looks from the other side sees the water before the steam.
        float reach = 3.2f * (float)great.High;
        var cloud = Batch(card, 110, _cloud, new(StormFront.Downwind * 18 - new Vector3(reach, 2, reach), new(2 * reach, reach, 2 * reach)), true);
        cloud.Position = Ground(great.At);
        for (int i = 0; i < cloud.Multimesh.InstanceCount; i++) cloud.Multimesh.SetInstanceCustomData(i, new(1, (float)great.Wide, 0));

        // One batch for all other steam. Every spot has a few clouds on their way.
        var spots = new List<(Vector2 At, Color Kind)>();
        var random = new Random(7);
        foreach (var vent in Geyser.Vents)
            for (int i = vent.High > 10 ? 2 : 1; i > 0; i--) spots.Add((vent.At, vent.High > 10 ? new(1.6f, 2.4f, 0) : new(.7f, .5f, 0)));
        for (float x = Field.Position.X; x < Field.End.X; x += 5)
            for (float z = Field.Position.Y; z < Field.End.Y; z += 5)
            {
                var at = new Vector2(x + 4 * random.NextSingle(), z + 4 * random.NextSingle());
                float draw = random.NextSingle();
                if (Island.Standing(at.X, at.Y) > Island.Height(at.X, at.Y)) { if (draw < .5f) spots.Add((at, new(1, 2, 0))); }
                else if (Island.Moisture(at.X, at.Y) > .7 && draw < .02f) spots.Add((at, new(.45f, .4f, 0)));
            }
        var steam = Batch(card, spots.Count * Puffs, _steam, new(Field.Position.X - 60, 60, Field.Position.Y - 60, Field.Size.X + 120, 160, Field.Size.Y + 120), true);
        for (int i = 0; i < spots.Count * Puffs; i++)
        {
            steam.Multimesh.SetInstanceTransform(i, new(Basis.Identity, Ground(spots[i / Puffs].At)));
            steam.Multimesh.SetInstanceCustomData(i, spots[i / Puffs].Kind);
        }
    }

    // The shader moves them, so they need a box of their own to be seen by.
    private MultiMeshInstance3D Batch(Mesh piece, int count, Material paint, Aabb room, bool kinds = false)
    {
        var mesh = new MultiMesh { TransformFormat = MultiMesh.TransformFormatEnum.Transform3D, UseCustomData = kinds, Mesh = piece, InstanceCount = count };
        for (int i = 0; i < count; i++) mesh.SetInstanceTransform(i, Transform3D.Identity);
        var node = new MultiMeshInstance3D { Multimesh = mesh, MaterialOverride = paint, CustomAabb = room, CastShadow = GeometryInstance3D.ShadowCastingSetting.Off, VisibilityRangeEnd = 1800 };
        AddChild(node);
        return node;
    }

    /// <summary>What every rider sees at this moment of the shared clock. The great column
    /// gives way before those who fly in it.</summary>
    internal void Animate(double clock, IEnumerable<Vector3> riders)
    {
        var great = _vents[0].Water;
        int flying = 0;
        foreach (var at in riders)
            if (flying < _riders.Length && at.DistanceSquaredTo(great.Position) < 900) _riders[flying++] = at;
        for (; flying < _riders.Length; flying++) _riders[flying] = Vector3.Zero;
        ((ShaderMaterial)great.MaterialOverride).SetShaderParameter("riders", _riders);
        foreach (var (vent, water, dome) in _vents)
        {
            double since = Geyser.Since(vent, clock);
            // The last water still has to come down.
            water.Visible = since > -10 && since < vent.Lasts + 5;
            dome.Visible = since < 1.1;
            ((ShaderMaterial)water.MaterialOverride).SetShaderParameter("since", (float)since);
            ((ShaderMaterial)dome.MaterialOverride).SetShaderParameter("since", (float)since);
        }
        _cloud.SetShaderParameter("since", (float)Geyser.Since(Geyser.Vents[0], clock));
        _steam.SetShaderParameter("clock", (float)(clock % 3600));
    }
}
