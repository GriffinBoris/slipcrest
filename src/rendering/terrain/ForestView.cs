using Godot;
using Slipcrest.Runtime;
using Slipcrest.World;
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
    private static readonly StringName Nearness = "nearness";
    private static TextureLayered? _sprigs, _forms;
    private static MeshLibrary? _library;

    /// <summary>The meshes and foliage atlases, fetched on other threads while the
    /// loading screen is up.</summary>
    internal static void Prepare(LoadingSteps steps)
    {
        if (_library != null) return;
        string[] paths = ["res://assets/ground/woodland.res", "res://assets/ground/sprigs.png", "res://assets/ground/sprigs_form.png"];
        steps.Add("Planting the woods", 1, () => { foreach (string path in paths) ResourceLoader.LoadThreadedRequest(path); });
        steps.Add("Planting the woods", 6, () =>
        {
            if (paths.Any(path => ResourceLoader.LoadThreadedGetStatus(path) == ResourceLoader.ThreadLoadStatus.InProgress)) return false;
            Ensure();
            return true;
        });
    }

    private static void Ensure()
    {
        _library ??= GD.Load<MeshLibrary>("res://assets/ground/woodland.res");
        _sprigs ??= GD.Load<TextureLayered>("res://assets/ground/sprigs.png");
        _forms ??= GD.Load<TextureLayered>("res://assets/ground/sprigs_form.png");
    }

    // Trees, the plants under them, and the few trees whose meshes cast shadows.
    private const int Plants = Variants + 6;
    private readonly PlantList[] _lists = new PlantList[Plants + Variants];
    private readonly MultiMesh[] _batches = new MultiMesh[Plants + Variants];
    private readonly ShaderMaterial _crown, _grass;
    /// <summary>The ferns and shrubs under the trees, which tires ride down.</summary>
    internal ShaderMaterial Cover => _grass;
    private readonly Canopy _light;
    private Vector2I _back = new(int.MaxValue, int.MaxValue);
    private Vector2I _center = new(int.MaxValue, int.MaxValue);
    private bool _lean;
    private int _felled;

    /// <summary>One of the meshes of the library: six trees, what grows under them, and from
    /// 12 on the light trees and the broken wood that Deadfall draws.</summary>
    internal static Mesh Form(int id)
    {
        Ensure();
        return _library!.GetItemMesh(id);
    }

    /// <summary>What the meshes of the library are painted with. Wood that broke has a shader of its own.</summary>
    internal static ShaderMaterial Material(bool grass, bool felled = false)
    {
        Ensure();
        var mat = new ShaderMaterial { Shader = felled ? GD.Load<Shader>("res://shaders/felled.gdshader") : GroundMaterial.Branches.Shader };
        mat.SetShaderParameter("sprays", _sprigs!);
        mat.SetShaderParameter("spray_form", _forms!);
        mat.SetShaderParameter("estuary_map", GroundMaterial.COAST);
        mat.SetShaderParameter("understory", grass);
        return mat;
    }

    /// <summary>The far trees of one cell of the forest.</summary>
    internal static void Grow(Vector2I cell, Rubble? rubble, PlantList into)
    {
        foreach (ref readonly var tree in Groundwork.Forest.At(cell)) Add(into, tree, Rubble.Stands(rubble, tree.Key) ? TreeFar : PlantBlocks.Gone);
    }

    private static void Add(PlantList into, in CoastalForest.Tree tree, float far = TreeFar) => into.Add(tree.Frame,
        new Color(tree.Shade, tree.Shade, tree.Shade), tree.Variant, tree.Neighbours, TreeNear, far);

    internal ForestView(GroundMesh parent, ShaderMaterial blades)
    {
        Ensure();
        (_crown, _grass) = (Material(false), Material(true));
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

    internal void Sync(Sand terrain, Vector2 eye, bool invalidate, bool lean)
    {
        const int step = 4;
        var center = (Vector2I)(eye / step).Floor();
        var (felled, rubble) = (terrain.vegetation.Felled, terrain.soil.Rubble);
        if (center == _center && _lean == lean && !invalidate && _felled == felled.Count) return;
        _center = center;
        if (_lean != lean) _crown.SetShaderParameter(Nearness, lean ? LeanNear : 1);
        _lean = lean;
        var boundary = (Vector2I)(eye / Size).Floor();
        if (invalidate || boundary != _back) _light.Survey(_back = boundary, rubble);
        else
            for (int i = _felled; i < felled.Count; i++) _light.Renew(felled[i], rubble);
        _felled = felled.Count;
        eye = ((Vector2)center + Vector2.One * .5f) * step;
        // The camera trails the rider and the list follows in steps.
        const float slack = step * .75f + 7;
        float limit = TreeNear * (lean ? LeanNear : 1) + slack;
        var low = (Vector2I)((eye - Vector2.One * limit) / Size).Floor();
        var high = (Vector2I)((eye + Vector2.One * limit) / Size).Floor();
        for (int z = low.Y; z <= high.Y; z++)
            for (int x = low.X; x <= high.X; x++)
                foreach (ref readonly var tree in Groundwork.Forest.At(new(x, z)))
                {
                    float away = eye.DistanceTo(tree.Point);
                    if (away > limit || !Rubble.Stands(rubble, tree.Key)) continue;
                    Add(_lists[tree.Variant], tree);
                    if (away <= ShadowNear + slack) Add(_lists[Plants + tree.Variant], tree);
                }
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
        for (int i = 0; i < _batches.Length; i++) _lists[i].Commit(_batches[i]);
    }
}
