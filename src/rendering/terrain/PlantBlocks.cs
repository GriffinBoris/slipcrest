using Godot;

namespace Slipcrest.Rendering.Terrain;

/// <summary>Instances in the layout that every plant shader reads. The colour
/// tints the plant. The custom data names its far form, the density of its
/// neighbours, where the far form takes over and where it is gone.</summary>
internal sealed class PlantList
{
    private const int Stride = 20;
    private float[] _data = new float[Stride * 32];
    private int _last;
    internal int Count { get; private set; }
    internal Vector3 Low { get; private set; } = Vector3.Inf;
    internal Vector3 High { get; private set; } = -Vector3.Inf;

    internal void Add(in Transform3D pose, Color tint, float form, float neighbours, float near, float far)
    {
        int i = Stride * Count++;
        if (i == _data.Length) Array.Resize(ref _data, i * 2);
        var b = pose.Basis;
        var at = pose.Origin;
        ReadOnlySpan<float> row = [b.X.X, b.Y.X, b.Z.X, at.X, b.X.Y, b.Y.Y, b.Z.Y, at.Y, b.X.Z, b.Y.Z, b.Z.Z, at.Z,
            tint.R, tint.G, tint.B, tint.A, form, neighbours, near, far];
        row.CopyTo(_data.AsSpan(i));
        Low = Low.Min(at);
        High = High.Max(at);
    }

    internal static MultiMesh Batch(Mesh mesh) => new()
    {
        TransformFormat = MultiMesh.TransformFormatEnum.Transform3D,
        UseColors = true,
        UseCustomData = true,
        Mesh = mesh
    };

    /// <summary>Upload the list and start a new one. The capacity only grows,
    /// so a rider who crosses a cell does not allocate.</summary>
    internal void Commit(MultiMesh batch)
    {
        if (Count > 0)
        {
            int size = _data.Length / Stride;
            if (batch.InstanceCount != size) batch.InstanceCount = size;
            RenderingServer.MultimeshSetBuffer(batch.GetRid(), _data);
        }
        if (Count != _last || batch.VisibleInstanceCount < 0) batch.VisibleInstanceCount = Count;
        _last = Count;
        Count = 0;
    }

    /// <summary>Move the plants that are gone by a distance to the front.</summary>
    internal int Partition(float far)
    {
        int first = 0;
        Span<float> spare = stackalloc float[Stride];
        for (int i = 0; i < Count; i++)
        {
            var row = _data.AsSpan(i * Stride, Stride);
            if (row[Stride - 1] > far) continue;
            var to = _data.AsSpan(first++ * Stride, Stride);
            row.CopyTo(spare);
            to.CopyTo(row);
            spare.CopyTo(to);
        }
        return first;
    }

    /// <summary>A batch of exactly these plants. The list keeps its buffer.</summary>
    internal MultiMesh? Batch(Mesh mesh, int from, int to)
    {
        if (from == to) return null;
        var batch = Batch(mesh);
        batch.InstanceCount = to - from;
        RenderingServer.MultimeshSetBuffer(batch.GetRid(), _data.AsSpan(from * Stride, (to - from) * Stride));
        return batch;
    }

    /// <summary>Upload the same plants once more after some of them have changed.</summary>
    internal void Renew(MultiMesh batch, int from) =>
        RenderingServer.MultimeshSetBuffer(batch.GetRid(), _data.AsSpan(from * Stride, batch.InstanceCount * Stride));

    internal void Clear()
    {
        Count = 0;
        Low = Vector3.Inf;
        High = -Vector3.Inf;
    }
}

/// <summary>The far forms of one population in fixed squares of the world. All
/// cameras share a square. It grows a few cells at a time, long before a rider
/// can see it, and the renderer culls it as a whole. Plants that are gone by the
/// distance `soon` have a batch of their own, which is left out farther away. The
/// cost of a cell counts against the budget of a frame.</summary>
internal sealed class PlantBlocks(int cell, int side, float range, float soon, int cost, bool trees, Action<Vector2I, PlantList> grow)
{
    internal const int Budget = 20;
    /// <summary>The range of a tree that something broke. It keeps its row, so a square never
    /// changes its length.</summary>
    internal const float Gone = .001f;
    internal readonly float Range = range, Soon = soon;
    // Lists that no square is filling. Their buffers serve the next ones.
    private static readonly Stack<PlantList> Spare = [];
    internal readonly int Size = cell * side;
    private readonly Dictionary<Vector2I, Block> _blocks = [];

    internal sealed class Block
    {
        internal PlantList? Plants;
        internal int Next, Views;
        internal MultiMesh? Early, Late;
        internal Aabb Bounds;
    }

    // Rows of corners from the tip to the foot. The shader fits the four rows of a
    // tree to its outline. A small plant is a plain quad.
    private static readonly Lazy<ArrayMesh> Tree = new(() => Card(4)), Small = new(() => Card(2));
    private readonly Mesh _shape = trees ? Tree.Value : Small.Value;

    private static ArrayMesh Card(int rows)
    {
        var points = new Vector3[rows * 2];
        var uv = new Vector2[rows * 2];
        var index = new int[(rows - 1) * 6];
        for (int i = 0; i < uv.Length; i++) uv[i] = new(i % 2 * 2 - 1, i / 2 / (rows - 1f));
        ReadOnlySpan<int> corners = [0, 1, 2, 2, 1, 3];
        for (int i = 0; i < index.Length; i++) index[i] = i / 6 * 2 + corners[i % 6];
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points;
        arrays[(int)Mesh.ArrayType.TexUV] = uv;
        arrays[(int)Mesh.ArrayType.Index] = index;
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return mesh;
    }

    internal static ShaderMaterial Material(string atlas, bool shadow = false)
    {
        var material = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/stand.gdshader") };
        material.SetShaderParameter("paint", GD.Load<TextureLayered>($"res://assets/ground/{atlas}.png"));
        material.SetShaderParameter("form", GD.Load<TextureLayered>($"res://assets/ground/{atlas}_form.png"));
        material.SetShaderParameter("shadow_card", shadow);
        return material;
    }

    internal Block Hold(Vector2I key)
    {
        if (!_blocks.TryGetValue(key, out var block)) _blocks.Add(key, block = new());
        block.Views++;
        return block;
    }

    internal void Release(Vector2I key)
    {
        if (_blocks.TryGetValue(key, out var block) && --block.Views == 0)
        {
            _blocks.Remove(key);
            Return(block);
        }
    }

    private static void Return(Block block)
    {
        if (block.Plants is not { } plants) return;
        plants.Clear();
        Spare.Push(plants);
        block.Plants = null;
    }

    /// <summary>Grow the next cells of a square. Returns the cells it used.</summary>
    internal int Grow(Vector2I key, Block block, int budget)
    {
        if (Ready(block)) return 0;
        var plants = block.Plants ??= Spare.Count > 0 ? Spare.Pop() : new();
        int used = 0;
        for (; block.Next < side * side && used < budget; block.Next++, used += cost)
            grow(key * side + new Vector2I(block.Next % side, block.Next / side), plants);
        if (!Ready(block)) return used;
        if (plants.Count > 0)
        {
            var reach = new Vector3(8, 2, 8);
            block.Bounds = new Aabb(plants.Low - reach, plants.High - plants.Low + reach * 2 + Vector3.Up * 20);
        }
        int early = plants.Partition(Soon);
        block.Early = plants.Batch(_shape, 0, early);
        block.Late = plants.Batch(_shape, early, plants.Count);
        Return(block);
        return used;
    }

    /// <summary>Grow the square around a place again, where a tree broke or has grown back.</summary>
    internal void Renew(Vector2 at)
    {
        var key = (Vector2I)(at / Size).Floor();
        if (!_blocks.TryGetValue(key, out var block)) return;
        if (!Ready(block))
        {
            block.Plants?.Clear();
            block.Next = 0;
            return;
        }
        var plants = Spare.Count > 0 ? Spare.Pop() : new();
        for (int i = 0; i < side * side; i++) grow(key * side + new Vector2I(i % side, i / side), plants);
        if (block.Late is { } late) plants.Renew(late, plants.Partition(Soon));
        plants.Clear();
        Spare.Push(plants);
    }

    internal bool Ready(Block block) => block.Next == side * side;
}

internal readonly record struct PlantPreview(Vector2 Previous, Vector2 Next);

/// <summary>What one camera shows of a population.</summary>
internal sealed class PlantView(Node3D parent, uint layers, Material material, float? range = null, bool shadow = false)
{
    private PlantBlocks? _source;
    private readonly Dictionary<Vector2I, (PlantBlocks.Block Block, MultiMeshInstance3D? Early, MultiMeshInstance3D? Late)> _held = [];
    private readonly List<Vector2I> _waiting = [];
    private Vector2 _last = Vector2.Inf;
    private float _reach;
    private PlantPreview? _preview;
    private readonly List<(Vector2I Key, PlantBlocks.Block Block)> _ahead = new(2);

    // Retain just the square under each neighbouring starting point. The
    // visible survey takes its own reference before we release the old pair.
    private void Prepare(PlantPreview? preview)
    {
        foreach (var (key, _) in _ahead) _source!.Release(key);
        _ahead.Clear();
        _preview = preview;
        if (preview is not { } pair || shadow) return;
        Hold(pair.Previous);
        Hold(pair.Next);

        void Hold(Vector2 at)
        {
            var key = (Vector2I)(at / _source!.Size).Floor();
            _ahead.Add((key, _source.Hold(key)));
        }
    }

    internal void Clear()
    {
        foreach (var (key, (_, early, late)) in _held)
        {
            _source!.Release(key);
            early?.QueueFree();
            late?.QueueFree();
        }
        Prepare(null);
        _held.Clear();
        _waiting.Clear();
        _last = Vector2.Inf;
    }

    internal void Sync(PlantBlocks source, Vector2 eye, float reach = 1, PlantPreview? preview = null)
    {
        if (source != _source) Clear();
        _source = source;
        float moved = eye.DistanceTo(_last);
        // A ride can start at the very point the garage was still filling.
        bool jump = moved > 400 || _preview.HasValue && !preview.HasValue;
        if (moved > source.Size * .125f || reach != _reach)
        {
            _last = eye;
            _reach = reach;
            Survey(source, eye, (range ?? source.Range) * reach);
        }
        if (_preview != preview) Prepare(preview);
        int budget = preview.HasValue ? 4 * PlantBlocks.Budget : jump ? int.MaxValue : PlantBlocks.Budget;
        while (_waiting.Count > 0 && budget > 0)
        {
            var key = _waiting[^1];
            var block = _held[key].Block;
            budget -= source.Grow(key, block, budget);
            if (!source.Ready(block)) break;
            _waiting.RemoveAt(_waiting.Count - 1);
            _held[key] = (block, Show(block, block.Early, source.Soon), Show(block, block.Late, 0));
        }
        foreach (var (key, block) in _ahead)
            source.Grow(key, block, PlantBlocks.Budget);
    }

    private MultiMeshInstance3D? Show(PlantBlocks.Block block, MultiMesh? batch, float until)
    {
        if (batch == null) return null;
        var node = new MultiMeshInstance3D
        {
            Layers = layers,
            TopLevel = true,
            Multimesh = batch,
            CustomAabb = block.Bounds,
            // Measured to the middle of the square.
            VisibilityRangeEnd = until > 0 ? until + block.Bounds.Size.Length() * .5f : 0,
            MaterialOverride = material,
            CastShadow = shadow ? GeometryInstance3D.ShadowCastingSetting.ShadowsOnly : GeometryInstance3D.ShadowCastingSetting.Off
        };
        parent.AddChild(node);
        return node;
    }

    private static float Gap(Vector2I key, int size, Vector2 eye)
    {
        var low = (Vector2)(key * size);
        return eye.DistanceTo(eye.Clamp(low, low + Vector2.One * size));
    }

    private void Survey(PlantBlocks source, Vector2 eye, float range)
    {
        int size = source.Size;
        // Ask for squares before they matter, and keep them a little longer.
        float want = range + size * .5f, keep = range + size;
        foreach (var key in _held.Keys.Where(key => Gap(key, size, eye) > keep).ToArray())
        {
            _held[key].Early?.QueueFree();
            _held[key].Late?.QueueFree();
            _held.Remove(key);
            _waiting.Remove(key);
            source.Release(key);
        }
        var low = (Vector2I)((eye - Vector2.One * want) / size).Floor();
        var high = (Vector2I)((eye + Vector2.One * want) / size).Floor();
        for (int z = low.Y; z <= high.Y; z++)
            for (int x = low.X; x <= high.X; x++)
            {
                var key = new Vector2I(x, z);
                if (_held.ContainsKey(key) || Gap(key, size, eye) > want) continue;
                _held.Add(key, (source.Hold(key), null, null));
                _waiting.Add(key);
            }
        _waiting.Sort((a, b) => Gap(b, size, eye).CompareTo(Gap(a, size, eye)));
    }
}
