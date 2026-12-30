using Godot;
using Slipcrest.Runtime;
using Slipcrest.World;
using static System.Math;
using static Slipcrest.World.CoastalForest;

namespace Slipcrest.Rendering.Terrain;

/// <summary>Visibility belongs to a camera. Tree positions and static
/// meshes are shared. Upload one compact buffer per visible group.</summary>
internal sealed class ForestView
{
    private const int Detail = 2;
    private static readonly StringName Flow = "flow";
    private static TextureLayered? _sprigs, _silhouettes;
    private static MeshLibrary? _library;
    private static bool _queued, _ready;

    // Fetch the library and texture arrays ahead of the
    // first visible trees. Direct drops finish during ride setup.
    // Collect all requests even if the rider turns back inland.
    internal static bool Prepare(float z)
    {
        bool visible = z is < -1216 and > -3500;
        if (_ready) return visible;
        if (!_queued && (z > -1000 || z < -3600)) return false;
        // Non-short-circuiting so every resource can start on the same frame.
        _ready = Fetch("res://assets/ground/woodland.res", ref _library, visible)
            & Fetch("res://assets/ground/sprigs.png", ref _sprigs, visible)
            & Fetch("res://assets/ground/stands.png", ref _silhouettes, visible);
        _queued = true;
        return visible;
    }

    private static bool Fetch<T>(string path, ref T? target, bool now) where T : Resource
    {
        if (target != null) return true;
        if (!_queued && now)
        {
            target = GD.Load<T>(path) ?? throw new InvalidDataException(path);
            return true;
        }
        if (!_queued) ResourceLoader.LoadThreadedRequest(path);
        if (!now && ResourceLoader.LoadThreadedGetStatus(path) == ResourceLoader.ThreadLoadStatus.InProgress) return false;
        target = (T)ResourceLoader.LoadThreadedGet(path) ?? throw new InvalidDataException(path);
        return true;
    }

    private readonly Batch[] _stands = new Batch[Variants * Detail + 6];
    private readonly ShaderMaterial _crown = Material(false), _grass = Material(true);
    private readonly Batch _far, _shade;
    private readonly Canopy _light;
    private readonly ShaderMaterial _woods = new() { Shader = GroundMaterial.DistantTrees.Shader };
    private Vector2I _back = new(int.MaxValue, int.MaxValue);
    private Vector2I _center = new(int.MaxValue, int.MaxValue);
    private bool _lean;

    private static ShaderMaterial Material(bool grass)
    {
        var mat = new ShaderMaterial { Shader = GroundMaterial.Branches.Shader };
        mat.SetShaderParameter("sprays", _sprigs!);
        mat.SetShaderParameter("estuary_map", GroundMaterial.COAST);
        mat.SetShaderParameter("understory", grass);
        return mat;
    }

    private sealed class Batch
    {
        private float[] _data = new float[16 * 32];
        private int _count, _last;
        private readonly MultiMesh _multi;
        internal Batch(GroundMesh parent, Mesh model, ShaderMaterial mat, bool shade, bool shadowOnly = false)
        {
            _multi = new MultiMesh
            {
                TransformFormat = MultiMesh.TransformFormatEnum.Transform3D,
                UseCustomData = true,
                Mesh = model
            };
            var view = new MultiMeshInstance3D
            {
                Layers = parent.Layers,
                TopLevel = true,
                MaterialOverride = mat,
                Multimesh = _multi,
                CastShadow = shadowOnly ? GeometryInstance3D.ShadowCastingSetting.ShadowsOnly :
                    shade ? GeometryInstance3D.ShadowCastingSetting.On : GeometryInstance3D.ShadowCastingSetting.Off
            };
            parent.AddChild(view);
        }

        internal void Push(in Transform3D pose, float light, int variant = 0)
        {
            int i = 16 * _count++;
            if (i == _data.Length) Array.Resize(ref _data, i * 2);
            var basis = pose.Basis;
            _data[i] = basis.X.X; _data[i + 1] = basis.Y.X; _data[i + 2] = basis.Z.X;
            _data[i + 3] = pose.Origin.X;
            _data[i + 4] = basis.X.Y; _data[i + 5] = basis.Y.Y; _data[i + 6] = basis.Z.Y;
            _data[i + 7] = pose.Origin.Y;
            _data[i + 8] = basis.X.Z; _data[i + 9] = basis.Y.Z; _data[i + 10] = basis.Z.Z;
            _data[i + 11] = pose.Origin.Z;
            _data[i + 12] = light;
            _data[i + 13] = variant;
        }

        internal void Commit()
        {
            if (_count != 0)
            {
                int size = _data.Length / 16;
                if (_multi.InstanceCount != size) _multi.InstanceCount = size;
                _multi.Buffer = _data;
            }
            if (_count != _last) _multi.VisibleInstanceCount = _count;
            _last = _count;
            _count = 0;
        }
    }

    internal ForestView(GroundMesh parent, ShaderMaterial blades)
    {
        _light = new Canopy(parent.material, blades);
        _woods.SetShaderParameter("crowns", _silhouettes!);
        var card = new QuadMesh { Size = new(12, 20), CenterOffset = new(0, 9.75f, 0) };
        _far = new(parent, card, _woods, false);
        // Mid-range crowns cast one sun-facing silhouette per tree. Close
        // enough to see individual branches, the real geometry takes over.
        var shadow = new ShaderMaterial { Shader = _woods.Shader };
        shadow.SetShaderParameter("crowns", _silhouettes!);
        shadow.SetShaderParameter("shadow_card", true);
        _shade = new(parent, card, shadow, false, true);
        for (int i = 0; i < _stands.Length; i++)
        {
            int lod = i / Variants;
            bool shrub = i >= Variants * Detail;
            _stands[i] = new(parent, _library!.GetItemMesh(i), shrub ? _grass : _crown, lod == 0 || i >= Variants * Detail + 4);
        }
    }

    private static readonly StringName Riders = "riders";
    private static readonly StringName Count = "vehicles";
    internal void Contact(Vector4[] rigs, int count)
    {
        _grass.SetShaderParameter(Riders, rigs);
        _grass.SetShaderParameter(Count, count);
    }

    internal void Wind(Vector4 flow)
    {
        _crown.SetShaderParameter(Flow, flow);
        _grass.SetShaderParameter(Flow, flow);
    }

    private void Horizon(CoastalForest forest, Vector2I center, float inner)
    {
        var eye = ((Vector2)center + Vector2.One * .5f) * Size;
        const int radius = 25;
        int z0 = Max(Low / Size, center.Y - radius);
        int z1 = Min(High / Size - 1, center.Y + radius);
        for (int z = z0; z <= z1; z++)
            for (int x = center.X - radius; x <= center.X + radius; x++)
            {
                var key = new Vector2I(x, z);
                if ((key - center).LengthSquared() > radius * radius) continue;
                foreach (var tree in forest.At(key))
                {
                    if (tree.Point.DistanceSquaredTo(eye) < inner * inner) continue;
                    _far.Push(tree.Frame, tree.Shade, tree.Variant);
                }
            }
        _far.Commit();
    }

    internal void Sync(Sand terrain, Vector2 eye, bool invalidate, bool lean)
    {
        var center = (Vector2I)(eye / 9).Floor();
        if (center == _center && _lean == lean && !invalidate) return;
        _center = center;
        bool change = invalidate || _lean != lean || _back.X == int.MaxValue;
        _lean = lean;
        var span = lean ? new Vector2(34, 49) : new Vector2(53, 70);
        var boundary = (Vector2I)(eye / Size).Floor();
        if (change || boundary != _back)
        {
            _back = boundary;
            _woods.SetShaderParameter("transition", span);
            _crown.SetShaderParameter("transition", span);
            _grass.SetShaderParameter("transition", lean ? new Vector2(26, 35) : new Vector2(49, 66));
            Horizon(terrain.soil.Forest, boundary, span.X - 31);
            _light.Survey(terrain.soil.Forest, boundary);
        }
        eye = ((Vector2)center + Vector2.One * .5f) * 9;
        float limit = span.Y + 16;
        float near = lean ? 15 : 25;
        var forest = terrain.soil.Forest;
        int x0 = Mathf.FloorToInt((eye.X - limit) / Size);
        int x1 = Mathf.FloorToInt((eye.X + limit) / Size);
        int z0 = Max(Low / Size, Mathf.FloorToInt((eye.Y - limit) / Size));
        int z1 = Min(High / Size - 1, Mathf.FloorToInt((eye.Y + limit) / Size));
        for (int z = z0; z <= z1; z++)
            for (int x = x0; x <= x1; x++)
            {
                var key = new Vector2I(x, z);
                foreach (var tree in forest.At(key))
                {
                    float d = eye.DistanceSquaredTo(tree.Point);
                    if (d > limit * limit) continue;
                    int level = d <= near * near ? 0 : 1;
                    var frame = tree.Frame;
                    _stands[level * Variants + tree.Variant].Push(frame, tree.Shade);
                    if (level != 0) _shade.Push(frame, tree.Shade, tree.Variant);
                }
            }
        if (eye.Y > Low - 90 && eye.Y < High + 90)
        {
            var c = (Vector2I)(eye / BankPlants.Size).Floor();
            int range = lean ? 3 : 5;
            int limit2 = lean ? 42 * 42 : 73 * 73;
            for (int j = -range; j <= range; j++)
                for (int i = -range; i <= range; i++)
                {
                    foreach (var clump in terrain.vegetation.Banks.At(c + new Vector2I(i, j), terrain.world_seed))
                    {
                        float dist = eye.DistanceSquaredTo(new(clump.Foot.X, clump.Foot.Z));
                        if (dist > limit2 || lean && clump.Kind == 1 && clump.Height < .53f) continue;
                        _stands[Variants * Detail + clump.Kind].Push(clump.Frame, clump.Sun);
                    }
                }
        }
        foreach (var batch in _stands) batch.Commit();
        _shade.Commit();
    }
}
