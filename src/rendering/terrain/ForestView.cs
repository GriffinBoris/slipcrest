using Godot;
using Slipcrest.Runtime;
using Slipcrest.World;
using static System.Math;
using static Slipcrest.World.CoastalForest;

namespace Slipcrest.Rendering.Terrain;

/// <summary>The trees and ground cover near one camera, as full meshes. Each
/// hands over to its far form, which PlantBlocks shares between the cameras.</summary>
internal sealed class ForestView
{
    // Where a far form takes over, in metres. The lighter quality moves the
    // trees in and leaves the small plants alone.
    internal const float TreeNear = 24, CoverNear = 17, LeanNear = .62f;
    // Meshes cast shadows this close, as SHADOW_SHARE in crossfade.gdshaderinc.
    private const float TreeFar = 2300, ShadowNear = .32f * TreeNear;
    private static readonly StringName Flow = "flow", Nearness = "nearness";
    private static TextureLayered? _sprigs, _forms;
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
            & Fetch("res://assets/ground/sprigs_form.png", ref _forms, visible);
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

    // Trees, the plants under them, and the few trees whose meshes cast shadows.
    private const int Plants = Variants + 6;
    private readonly PlantList[] _lists = new PlantList[Plants + Variants];
    private readonly MultiMesh[] _batches = new MultiMesh[Plants + Variants];
    private readonly ShaderMaterial _crown = Material(false), _grass = Material(true);
    private readonly Canopy _light;
    private Vector2I _back = new(int.MaxValue, int.MaxValue);
    private Vector2I _center = new(int.MaxValue, int.MaxValue);
    private bool _lean;

    private static ShaderMaterial Material(bool grass)
    {
        var mat = new ShaderMaterial { Shader = GroundMaterial.Branches.Shader };
        mat.SetShaderParameter("sprays", _sprigs!);
        mat.SetShaderParameter("spray_form", _forms!);
        mat.SetShaderParameter("estuary_map", GroundMaterial.COAST);
        mat.SetShaderParameter("understory", grass);
        return mat;
    }

    /// <summary>The far trees of one cell of the forest.</summary>
    internal static void Grow(CoastalForest forest, Vector2I cell, PlantList into)
    {
        foreach (var tree in forest.Survey(cell)) Add(into, tree);
    }

    private static void Add(PlantList into, in CoastalForest.Tree tree) => into.Add(tree.Frame,
        new Color(tree.Shade, tree.Shade, tree.Shade), tree.Variant, tree.Neighbours, TreeNear, TreeFar);

    internal ForestView(GroundMesh parent, ShaderMaterial blades)
    {
        _light = new Canopy(parent.material, blades);
        blades.SetShaderParameter("sprays", _sprigs!);
        blades.SetShaderParameter("spray_form", _forms!);
        for (int i = 0; i < _batches.Length; i++)
        {
            bool shrub = i is >= Variants and < Plants, shadow = i >= Plants;
            _lists[i] = new();
            _batches[i] = PlantList.Batch(_library!.GetItemMesh(shadow ? i - Plants : i));
            parent.AddChild(new MultiMeshInstance3D
            {
                Layers = parent.Layers,
                TopLevel = true,
                MaterialOverride = shrub ? _grass : _crown,
                Multimesh = _batches[i],
                CastShadow = shadow ? GeometryInstance3D.ShadowCastingSetting.ShadowsOnly
                    : i is >= Variants + 4 and < Plants ? GeometryInstance3D.ShadowCastingSetting.On : GeometryInstance3D.ShadowCastingSetting.Off
            });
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

    internal void Sync(Sand terrain, Vector2 eye, bool invalidate, bool lean)
    {
        const int step = 4;
        var center = (Vector2I)(eye / step).Floor();
        if (center == _center && _lean == lean && !invalidate) return;
        _center = center;
        if (_lean != lean) _crown.SetShaderParameter(Nearness, lean ? LeanNear : 1);
        _lean = lean;
        var boundary = (Vector2I)(eye / Size).Floor();
        if (invalidate || boundary != _back)
        {
            _back = boundary;
            _light.Survey(terrain.soil.Forest, boundary);
        }
        eye = ((Vector2)center + Vector2.One * .5f) * step;
        // The camera trails the rider and the list follows in steps.
        const float slack = step * .75f + 7;
        float limit = TreeNear * (lean ? LeanNear : 1) + slack;
        var forest = terrain.soil.Forest;
        var low = (Vector2I)((eye - Vector2.One * limit) / Size).Floor();
        var high = (Vector2I)((eye + Vector2.One * limit) / Size).Floor();
        for (int z = Max(Low / Size, low.Y); z <= Min(High / Size - 1, high.Y); z++)
            for (int x = low.X; x <= high.X; x++)
                foreach (var tree in forest.At(new(x, z)))
                {
                    float away = eye.DistanceTo(tree.Point);
                    if (away <= limit) Add(_lists[tree.Variant], tree);
                    if (away <= ShadowNear + slack) Add(_lists[Plants + tree.Variant], tree);
                }
        if (eye.Y > Low - 90 && eye.Y < High + 90)
        {
            limit = CoverNear + slack;
            var c = (Vector2I)(eye / BankPlants.Size).Floor();
            int range = Mathf.CeilToInt(limit / BankPlants.Size);
            for (int j = -range; j <= range; j++)
                for (int i = -range; i <= range; i++)
                    foreach (var clump in terrain.vegetation.Banks.At(c + new Vector2I(i, j), terrain.world_seed))
                    {
                        if (eye.DistanceSquaredTo(new(clump.Foot.X, clump.Foot.Z)) > limit * limit) continue;
                        var sun = new Color(clump.Sun, clump.Sun, clump.Sun);
                        _lists[Variants + clump.Kind].Add(clump.Frame, sun, BankPlants.Form + clump.Kind, 0, CoverNear, BankPlants.Reach);
                    }
        }
        for (int i = 0; i < _batches.Length; i++) _lists[i].Commit(_batches[i]);
    }
}
