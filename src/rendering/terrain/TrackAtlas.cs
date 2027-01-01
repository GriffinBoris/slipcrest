using Slipcrest.Runtime;
using Slipcrest.Simulation.Terrain;
using Godot;
using GArray = Godot.Collections.Array<Godot.Image>;
using GMap = Godot.Collections.Dictionary;

namespace Slipcrest.Rendering.Terrain;

/// <summary>
/// Each camera has a small page table, while absolute world pages and their
/// textures are shared. A full pool can split into two independent pools.
/// A recycled physical layer is never addressed by an old world coordinate.
/// </summary>
public partial class TrackAtlas : RefCounted
{
    private const int Near = 24, Far = 32, Tile = 128, Small = 32;
    private static readonly Vector2I[] Edges = [Vector2I.Zero, Vector2I.Left, Vector2I.Up, -Vector2I.One];
    private readonly record struct Revision(ulong World, long Survey, long Edits);
    private sealed class Page(int slot)
    {
        internal readonly int Slot = slot;
        internal int References;
        internal Revision Uploaded;
    }

    private sealed class Pool(int side, int tile, params Image.Format[] channels)
    {
        internal readonly int Width = side;
        internal readonly Dictionary<Vector2I, Page> Pages = [];
        internal readonly SortedSet<int> Free = new(Enumerable.Range(0, side * side));
        internal readonly Image.Format[] Formats = channels;
        // UpdateLayer consumes a complete image. Keep one set of staging
        // channels per pool, including the extra border texels, instead of
        // allocating three Godot objects for every dirty page every frame.
        internal readonly Image[] Staging = Array.ConvertAll(channels,
            format => Image.CreateEmpty(tile, tile, false, format));
        internal readonly Texture2DArray[] Textures = new Texture2DArray[channels.Length];
        internal int Uploads;

        internal void Allocate(LoadingSteps? steps)
        {
            for (int i = 0; i < Formats.Length; i++)
            {
                int channel = i;
                if (steps == null) AllocateChannel(channel);
                else steps.Add("Preparing tyre tracks", 2, () => AllocateChannel(channel));
            }
        }

        private void AllocateChannel(int channel)
        {
            var copies = new GArray();
            using var array = (Godot.Collections.Array)copies;
            using var blank = Image.CreateEmpty(tile, tile, false, Formats[channel]);
            copies.Resize(Width * Width);
            for (int layer = 0; layer < copies.Count; ++layer) copies[layer] = blank;
            var texture = new Texture2DArray();
            var error = texture.CreateFromImages(copies);
            if (error != Error.Ok) throw new InvalidOperationException($"Track atlas allocation failed ({error})");
            Textures[channel] = texture;
        }

        internal Page? Claim(Vector2I key)
        {
            if (Pages.TryGetValue(key, out var p)) return p;
            if (Free.Count == 0) return null;
            int slot = Mathf.PosMod(key.X, Width) + Mathf.PosMod(key.Y, Width) * Width;
            if (!Free.Remove(slot))
            {
                slot = Free.Min;
                Free.Remove(slot);
            }
            return Pages[key] = new Page(slot);
        }

        internal void Release(Vector2I key)
        {
            var p = Pages[key];
            if (--p.References != 0) return;
            Free.Add(p.Slot);
            Pages.Remove(key);
        }
    }

    private sealed class Window
    {
        internal Pool Pool = null!;
        internal Rect2I Area;
        internal readonly Dictionary<Vector2I, int> Layers = [];
        internal readonly HashSet<Vector2I> Deferred = [];
        internal readonly HashSet<Vector2I> Work = [];
        internal bool Changed;

        internal void Remove(Vector2I key)
        {
            if (!Layers.Remove(key)) return;
            Pool.Release(key);
            Changed = true;
        }

        internal void Clear()
        {
            foreach (var key in Layers.Keys) Pool.Release(key);
            Layers.Clear();
            Deferred.Clear();
            Area = default;
        }

        internal void Move(Vector2I center, bool reset)
        {
            Work.Clear();
            Changed = false;
            int width = Pool.Width;
            var next = new Rect2I(center - Vector2I.One * (width / 2), Vector2I.One * width);
            if (!reset && Area == next) return;
            Changed = true;
            if (reset) Clear();
            foreach (var key in Layers.Keys)
                if (!next.HasPoint(key)) Remove(key);
            foreach (var key in Deferred)
                if (next.HasPoint(key)) Work.Add(key);
            Deferred.Clear();
            for (int y = 0; y < width; y++)
                for (int x = 0; x < width; x++)
                {
                    var key = next.Position + new Vector2I(x, y);
                    if (!Area.HasPoint(key)) Work.Add(key);
                }
            Area = next;
        }

        // One more than the layer. A half means no page here but one next to it. Around a zero
        // no tire has been, and the ground need not look for tracks at all.
        internal void Map(float[] indices, int offset)
        {
            foreach (var (key, layer) in Layers)
            {
                var p = key - Area.Position;
                for (int y = Math.Max(0, p.Y - 1); y <= Math.Min(Area.Size.Y - 1, p.Y + 1); y++)
                    for (int x = Math.Max(0, p.X - 1); x <= Math.Min(Area.Size.X - 1, p.X + 1); x++)
                        if (indices[offset + y * Far + x] == 0) indices[offset + y * Far + x] = .5f;
                indices[offset + p.Y * Far + p.X] = layer + 1;
            }
        }
    }

    private readonly Window _near = new(), _far = new();
    // Pools of its own for a view that shares, made before the ride, for when the riders part.
    private TrackAtlas? _spare;
    private readonly float[] _indices = new float[Far * (Near + Far)];
    private readonly byte[] _bytes = new byte[Far * (Near + Far) * 4];
    private readonly Dictionary<Vector2I, Image> _reduced = [];
    private readonly List<Image> _scratch = [];
    private readonly Image _table = Image.CreateEmpty(Far, Near + Far, false, Image.Format.Rf);
    public ImageTexture Addresses { get; private set; } = null!;
    public Texture2DArray Cuts => _near.Pool.Textures[0];
    public Texture2DArray Density => _near.Pool.Textures[1];
    public Texture2DArray Substrate => _near.Pool.Textures[2];
    public Texture2DArray Distant => _far.Pool.Textures[0];
    public Vector4I Origin => new(_near.Area.Position.X, _near.Area.Position.Y, _far.Area.Position.X, _far.Area.Position.Y);
    public int Uploads => _near.Pool.Uploads + _far.Pool.Uploads;
    public bool Deferred(Vector2I key) => _far.Deferred.Contains(key);
    public int Layer(Vector2I key, bool far) => (far ? _far : _near).Layers.GetValueOrDefault(key, -1);
#if DEBUG
    public bool Unused(int slot, bool far) => (far ? _far : _near).Pool.Free.Contains(slot);
#endif
    public static Vector2I Group(Vector2I k) => new(k.X >> 1, k.Y >> 1);

    public void Setup(TrackAtlas? shared)
    {
        Addresses = ImageTexture.CreateFromImage(_table);
        if (shared != null)
        {
            _near.Pool = shared._near.Pool;
            _far.Pool = shared._far.Pool;
            _spare = new();
            _spare.Allocate();
        }
        else Allocate();
    }

    internal void Allocate(LoadingSteps? steps = null)
    {
        _near.Pool = new Pool(Near, Tile + 1, Image.Format.Rf, Image.Format.R8, Image.Format.Rgh);
        _far.Pool = new Pool(Far, Small * 2 + 1, Image.Format.Rf);
        _near.Pool.Allocate(steps);
        _far.Pool.Allocate(steps);
    }

    public void Detach()
    {
        _near.Clear();
        _far.Clear();
    }

    private static Image[]? Assemble(SandSimulation model, Vector2I key,
        bool far, Dictionary<Vector2I, Image> reduced,
        Image[]? staging = null, List<Image>? scratch = null)
    {
        int step = far ? 2 : 1, side = far ? Small : Tile;
        Image[]? images = null;
        for (int j = 0; j <= step; ++j)
            for (int i = 0; i <= step; ++i)
            {
                var offset = new Vector2I(i, j);
                var cell = key * step + offset;
                if (!model.HasPatch(cell)) continue;
                if (images == null)
                {
                    if (staging == null)
                        images = [Image.CreateEmpty(side * step + 1, side * step + 1, false, Image.Format.Rf)];
                    else
                    {
                        images = staging;
                        // A missing neighbor is exactly zero in every
                        // channel. Transparent white is a 1 m mound in RF.
                        foreach (var image in images) image.Fill(default);
                    }
                }
                var rect = new Rect2I(0, 0, i == step ? 1 : side, j == step ? 1 : side);
                if (far && reduced.TryGetValue(cell, out var cached))
                {
                    images[0].BlitRect(cached, rect, offset * side);
                    continue;
                }
                var patch = model.Inspect(cell)!;
                if (far)
                {
                    // Far patches are reused within a frame when a seam
                    // borrows a row. A dense teleport may need more than
                    // the hot set, release those extra wrappers after use.
                    int index = reduced.Count;
                    Image height;
                    if (scratch != null && index < scratch.Count)
                    {
                        height = scratch[index];
                        height.CopyFrom(patch.Height);
                    }
                    else
                    {
                        height = (Image)patch.Height.Duplicate();
                        scratch?.Add(height);
                    }
                    height.Resize(Small * 2, Small * 2, Image.Interpolation.Bilinear);
                    height.Resize(Small, Small, Image.Interpolation.Bilinear);
                    reduced.Add(cell, height);
                    images[0].BlitRect(height, rect, offset * side);
                }
                else
                {
                    images[0].BlitRect(patch.Height, rect, offset * side);
                    images[1].BlitRect(patch.Pressure, rect, offset * side);
                    images[2].BlitRect(patch.Below, rect, offset * side);
                }
                patch.ReleaseTemporary();
            }
        return images;
    }

#if DEBUG
    // Used by the offline seam and archive probes without a graphics device.
    public static Image? Reduce(SandSimulation model, Vector2I key, GMap reduced)
    {
        var cache = new Dictionary<Vector2I, Image>();
        foreach (var pair in reduced) cache.Add(pair.Key.AsVector2I(), pair.Value.As<Image>());
        var result = Assemble(model, key, true, cache);
        foreach (var pair in cache) reduced[pair.Key] = pair.Value;
        return result?[0];
    }
#endif

    private bool Upload(Window view, SandSimulation model, Revision revision)
    {
        var pool = view.Pool;
        bool far = view == _far;
        foreach (var key in view.Work)
        {
            if (far)
            {
                var delta = (key - view.Area.GetCenter()).Abs();
                if (Math.Max(delta.X, delta.Y) <= 3)
                {
                    view.Deferred.Add(key);
                    view.Remove(key);
                    continue;
                }
            }
            if (!pool.Pages.TryGetValue(key, out var page) || page.Uploaded != revision)
            {
                var images = Assemble(model, key, far, _reduced, pool.Staging, _scratch);
                if (images == null)
                {
                    view.Remove(key);
                    continue;
                }
                page = pool.Claim(key);
                if (page == null) return false;
                for (int i = 0; i < images.Length; ++i)
                    pool.Textures[i].UpdateLayer(images[i], page.Slot);
                page.Uploaded = revision;
                pool.Uploads++;
            }
            if (view.Layers.TryAdd(key, page.Slot))
            {
                ++page.References;
                view.Changed = true;
            }
        }
        return true;
    }

    public bool Sync(SandSimulation model, Vector2I center, long revision, bool reset)
    {
        var version = new Revision(model.GetInstanceId(), revision, model.Edits);
        _near.Move(center, reset);
        _far.Move(Group(center), reset);
        foreach (var pair in model.Dirty)
        {
            var changed = pair.Key.AsVector2I();
            int mask = pair.Value.AsInt32();
            for (int i = 0; i < Edges.Length; ++i)
            {
                var key = changed + Edges[i];
                if ((i == 0 || (mask & 1 << (i - 1)) != 0) && _near.Area.HasPoint(key)) _near.Work.Add(key);
                var far = Group(key);
                if (_far.Area.HasPoint(far)) _far.Work.Add(far);
            }
        }
        bool fits = Upload(_near, model, version) && Upload(_far, model, version);
        if (_scratch.Count > 64)
        {
            for (int i = 64; i < _scratch.Count; i++) _scratch[i].Dispose();
            _scratch.RemoveRange(64, _scratch.Count - 64);
        }
        _reduced.Clear();
        if (!fits)
        {
            // Two disjoint, densely tracked regions can exceed one camera's
            // capacity. Only the requesting view changes textures.
            Detach();
            if (_spare == null) Allocate();
            else (_near.Pool, _far.Pool, _spare) = (_spare._near.Pool, _spare._far.Pool, null);
            return Sync(model, center, revision, true);
        }
        if (!_near.Changed && !_far.Changed) return false;
        Array.Clear(_indices);
        _near.Map(_indices, 0);
        _far.Map(_indices, Near * Far);
        Buffer.BlockCopy(_indices, 0, _bytes, 0, _bytes.Length);
        _table.SetData(Far, Near + Far, false, Image.Format.Rf, _bytes);
        Addresses.Update(_table);
        return true;
    }
}
