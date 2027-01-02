using System.Runtime.InteropServices;
using Godot;
using Slipcrest.Rendering.Effects;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Runtime;
using static System.MathF;

namespace Slipcrest.World;

/// <summary>Trees that somebody rode down: how they go over and lie there, the stumps that
/// stay, and the wood that flies. It only shows them. Rubble alone moves them.</summary>
public partial class Deadfall : Node3D
{
    // Places in the library of the woods.
    private const int Light = 12, Stump = 18, Torn = 19, Pieces = 20;
    // How far from an eye a whole mesh, a light one and a stump reach, in metres. One that falls is seen from farther.
    private const float Near = 40, Far = 150, Low = 70, Falls = 400;
    // How far an eye goes before those that it may see are looked up again.
    private const float Step = 6;
    // Numbers of the shader for wood that is no plant any more, by what covers it.
    private const int Loose = 25, Husk = 28;

    private static readonly string[] Kinds = ["palm", "tree", "bush"];

    /// <summary>A tree as it is drawn while it stands, and what is known of it since.</summary>
    private struct Tree
    {
        internal int Form;
        internal Transform3D Frame;
        internal Color Tint, Bark;
        internal float Neighbours, Reach, Yaw;    // The last one is the way in which it broke
        internal Timber.Trunk Foot;
        internal bool Down, Landed;
    }

    // A tree of the woods has a form, and those at the sites follow. A dead trunk has only what broke of it.
    private const int Palm = 6, Thorn = 7, Bush = 8, Dead = 9;
    private readonly List<Tree> _trees = [];
    private readonly List<Vector3> _eyes = [];
    private readonly (PlantList Rows, MultiMesh Copies)[] _batches = new (PlantList, MultiMesh)[Loose];
    private readonly Random _rng = new(7411);
    private Rubble? _rubble;
    private int _seen, _shown;
    private bool _posed;

    public override void _Ready()
    {
        var wood = ForestView.Material(false, true);
        for (int i = 0; i < CoastalForest.Variants; i++)
        {
            Add(i, ForestView.Form(i), wood, false);
            // The light ones draw the shadows of both.
            Add(Light + i, ForestView.Form(Light + i), wood, true);
        }
        Add(Stump, ForestView.Form(Stump), wood, false);
        Add(Torn, ForestView.Form(Torn), wood, false);
        for (int i = 0; i < Kinds.Length; i++) Add(Palm + i, DesertPlants.plant(Kinds[i]), null, true).SetInstanceShaderParameter("limit", Far);
        for (int i = 0; i < Shapes; i++) AddChild(_wood[i] = new(Most[i], ForestView.Form(Pieces + i), wood));
        _wood[0].CastShadow = GeometryInstance3D.ShadowCastingSetting.On;
    }

    private MultiMeshInstance3D Add(int id, Mesh mesh, Material? paint, bool shadow)
    {
        _batches[id] = (new(), PlantList.Batch(mesh));
        var node = new MultiMeshInstance3D
        {
            Multimesh = _batches[id].Copies, MaterialOverride = paint, CustomAabb = new(Vector3.One * -50000, Vector3.One * 100000),
            CastShadow = shadow ? GeometryInstance3D.ShadowCastingSetting.On : GeometryInstance3D.ShadowCastingSetting.Off
        };
        AddChild(node);
        return node;
    }

    // Another ride finds every tree where it grew.
    private void Meet(Rubble? rubble)
    {
        if (rubble == _rubble) return;
        (_rubble, _seen, _shown, _posed) = (rubble, 0, 0, true);
        _trees.Clear();
        _chips.Clear();
        _wake = 0;
        _crowns.Clear();
    }

    /// <summary>Take every tree that broke since the last frame out of the views where it stood, put back what
    /// has grown again, and let the wood fly on.</summary>
    internal void Follow(Sand sand, ReadOnlySpan<(Vector3 At, Vector3 Velocity)> riders, float dt)
    {
        Meet(sand.soil.Rubble);
        Sounds.Clear();
        if (_rubble is not { } rubble) return;
        var stones = rubble.Stones;
        for (int i = 0; i < stones.Length && rubble.Changes != _seen; i++)
        {
            int root = rubble.Solids.Root(stones[i].Body);
            if (i == _trees.Count) _trees.Add(Grown(rubble.Solids, root));
            ref var tree = ref CollectionsMarshal.AsSpan(_trees)[i];
            if (tree.Form < 0 || tree.Down != rubble.Stands(root)) continue;
            tree.Down = !tree.Down;
            tree.Landed = Down(stones[i]);
            var way = stones[i].Moves ? stones[i].Velocity : stones[i].Turn.Y;
            tree.Yaw = Atan2(-way.Z, way.X);
            tree.Reach = stones[i].Moves ? Falls : Far;
            uint key = rubble.Solids.Bodies[root].Key;
            if (Timber.Grew(key)) sand.vegetation.Renew(new(tree.Frame.Origin.X, tree.Frame.Origin.Z), Timber.Wild(key));
            // Whoever hears of it too late finds it on its way or on the ground, and not as it breaks.
            if (!tree.Down || !stones[i].Moves || stones[i].At.DistanceSquaredTo(rubble.Solids.Bodies[stones[i].Body].Pose.Origin) > 1) continue;
            Burst(tree, stones[i], rubble.Solids.Left(stones[i].Body), riders);
            Crack(rubble.Solids, i, stones[i]);
        }
        _seen = rubble.Changes;
        for (int i = 0; i < _trees.Count; i++)
        {
            ref var tree = ref CollectionsMarshal.AsSpan(_trees)[i];
            if (!tree.Down) continue;
            if (!tree.Landed && Down(stones[i])) Land(sand.soil, ref tree, stones[i]);
            if (!stones[i].Moves) tree.Reach = Mathf.MoveToward(tree.Reach, Far, dt * 150);
        }
        Fly(sand.soil, dt);
        Foresee(rubble, dt);
    }

    // How a body looks where it grew. Form is below zero for a stone.
    private static Tree Grown(LandmarkSolids solids, int root)
    {
        ref readonly var body = ref solids.Bodies[root];
        if (body.Wood == null) return new() { Form = -1 };
        if (Timber.Wild(body.Key))
        {
            ref readonly var tree = ref Groundwork.Forest.Trees[body.Piece];
            return new()
            {
                Form = tree.Variant, Frame = tree.Frame, Tint = new(tree.Shade, tree.Shade, tree.Shade), Neighbours = tree.Neighbours, Foot = Timber.Read(solids, root),
                Bark = (tree.Pine ? new Color(.108f, .074f, .052f) : new Color(.176f, .156f, .124f)) * tree.Shade
            };
        }
        if (!Timber.Grew(body.Key)) return new() { Form = Dead, Foot = Timber.Read(solids, root), Bark = new(.23f, .21f, .18f), Tint = Colors.White };
        var (_, kind, pose) = Groundwork.Plants[body.Piece];
        int form = Palm + Array.IndexOf(Kinds, kind);
        return new() { Form = form, Frame = pose, Tint = Colors.White, Foot = form == Bush ? default : Timber.Read(solids, root), Bark = form == Palm ? new(.12f, .075f, .042f) : new(.17f, .115f, .075f) };
    }

    /// <summary>Draw them where they are now. A replay hands over the bodies as they were.</summary>
    internal void Show(Rubble? rubble, Rubble.Stone[]? then, ReadOnlySpan<Vector3> eyes)
    {
        Meet(rubble);
        bool changed = then != null || _posed || rubble != null && (rubble.Moving > 0 || rubble.Changes != _shown) || eyes.Length != _eyes.Count;
        for (int i = 0; i < eyes.Length && !changed; i++) changed = eyes[i].DistanceSquaredTo(_eyes[i]) > Step * Step;
        if (!changed) return;
        (_shown, _posed) = (rubble?.Changes ?? 0, then != null);
        _eyes.Clear();
        foreach (var eye in eyes) _eyes.Add(eye);
        for (int i = 0; i < _trees.Count; i++)
            if (_trees[i].Form >= 0 && (then != null || _trees[i].Down)) Draw(rubble!, _trees[i], then?[i] ?? rubble!.Stones[i]);
        foreach (var (rows, copies) in _batches) rows?.Commit(copies);
    }

    // Whether its crown has come down.
    private static bool Down(in Rubble.Stone stone) => !stone.Moves || stone.Turn.Y.Y < .2f;

    private void Draw(Rubble rubble, in Tree tree, in Rubble.Stone stone)
    {
        float far = float.MaxValue;
        foreach (var eye in _eyes) far = Min(far, new Vector2(eye.X - stone.At.X, eye.Z - stone.At.Z).Length());
        if (far > tree.Reach + Step) return;
        ref readonly var body = ref rubble.Solids.Bodies[stone.Body];
        bool whole = rubble.Laid(stone);
        float cut = whole || tree.Form == Bush ? 0 : Timber.Break(rubble.Solids, stone.Body);
        // From where anything about it was to where it is now.
        var turn = stone.Turn * body.Pose.Basis.Transposed();
        var now = new Transform3D(turn, stone.At - turn * body.Pose.Origin);
        if (tree.Form < Dead)
        {
            var frame = now * tree.Frame;
            if (tree.Form == Bush) frame = Flat(frame, turn.Y.Y);
            if (tree.Form < Palm)
            {
                if (far < Near + Step) _batches[tree.Form].Rows.Add(frame, tree.Tint, tree.Form + cut / 10, tree.Neighbours, Near, tree.Reach);
                _batches[Light + tree.Form].Rows.Add(frame, tree.Tint, tree.Form + cut / 10, tree.Neighbours, -Near, tree.Reach);
            }
            else _batches[tree.Form].Rows.Add(frame, tree.Tint, cut / 10, 0, 0, 0);
        }
        if (whole || tree.Form == Bush || far > Low + Step) return;
        int bark = Coat(tree);
        var shade = tree.Bark * (1 - .4f * tree.Neighbours);
        // What stands highest on the stump is what the trunk has lost there.
        var yaw = new Basis(new Quaternion(Vector3.Up, tree.Foot.Up)) * new Basis(Vector3.Up, tree.Yaw);
        float thick = tree.Foot.Radius / .2f, high = Mathf.Clamp(thick, .6f, 1.5f), end = tree.Foot.At(cut) / .2f;
        _batches[Stump].Rows.Add(new(yaw.ScaledLocal(new(thick, high, thick)), tree.Foot.Foot + tree.Foot.Up * Timber.Stump), shade, bark, 0, Low, 0);
        // Above its fork a tree ends in many limbs.
        bool wild = tree.Form < Palm;
        float up = wild ? cut / tree.Frame.Basis.Y.Length() : 0;
        if (wild && up > CoastalForest.Fork(tree.Form) || tree.Form == Thorn && rubble.Solids.Left(stone.Body)) return;
        var heart = wild ? tree.Frame * CoastalForest.Heart(tree.Form, up) : tree.Foot.Foot + tree.Foot.Up * cut;
        _batches[Torn].Rows.Add(new((turn * yaw * new Basis(Vector3.Back, Mathf.Pi)).ScaledLocal(new(end, high, end)), now * heart), shade, bark, 0, Low, 0);
    }

    // A bush gives way in itself. The farther it is over, the flatter it lies.
    private static Transform3D Flat(in Transform3D frame, float upright)
    {
        float left = Mathf.Lerp(.22f, 1, Mathf.Clamp(upright, 0, 1));
        return new(new Basis(Flatter(frame.Basis.X), Flatter(frame.Basis.Y), Flatter(frame.Basis.Z)), frame.Origin);
        Vector3 Flatter(Vector3 axis) => axis with { Y = axis.Y * left };
    }
}
