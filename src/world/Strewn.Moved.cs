using Godot;
using static System.Math;

namespace Slipcrest.World;

// Stones and wood that were knocked about. The batch that they were laid out in leaves them
// out. For each shape there is one more, which draws them where they lie now.
public partial class Strewn
{
    private sealed class Heap(MultiMesh copies)
    {
        internal const int Stride = 16;
        internal float[] Rows = new float[16 * Stride];
        internal int Count;

        internal void Add(in Basis b, Vector3 at, Color look)
        {
            if (Count * Stride == Rows.Length) Array.Resize(ref Rows, Rows.Length * 2);
            ReadOnlySpan<float> row = [b.X.X, b.Y.X, b.Z.X, at.X, b.X.Y, b.Y.Y, b.Z.Y, at.Y, b.X.Z, b.Y.Z, b.Z.Z, at.Z, look.R, look.G, look.B, look.A];
            row.CopyTo(Rows.AsSpan(Count++ * Stride));
        }

        internal void Commit()
        {
            if (Count > 0)
            {
                if (copies.InstanceCount != Rows.Length / Stride) copies.InstanceCount = Rows.Length / Stride;
                RenderingServer.MultimeshSetBuffer(copies.GetRid(), Rows);
            }
            copies.VisibleInstanceCount = Count;
        }
    }

    // How far an eye goes before those that it may see are looked up again.
    private const float Step = 6;
    private LandmarkModel.Part[] _shapes = [];
    private List<Piece> _pieces = [];
    private readonly Dictionary<uint, int> _lost = [];
    private readonly Dictionary<int, Heap> _heaps = [];
    private readonly List<Vector3> _eyes = [];
    private Rubble? _rubble;
    private int _told;
    private bool _moving;

    /// <summary>Draw whatever has left its place where it is now.</summary>
    internal void Show(Rubble? rubble, ReadOnlySpan<Vector3> eyes)
    {
        bool changed = rubble != _rubble;
        if (changed)
        {
            // Another ride finds everything where it was laid out.
            var old = _lost.Keys.ToHashSet();
            _lost.Clear();
            if (old.Count > 0)
                foreach (var piece in _pieces)
                    if (old.Contains(piece.Key)) Leave(piece);
            (_rubble, _told) = (rubble, 0);
        }
        if (rubble == null) return;
        for (; _told < rubble.Stones.Length; _told++, changed = true)
        {
            ref readonly var body = ref rubble.Solids.Bodies[rubble.Stones[_told].Body];
            var piece = _pieces[body.Piece];
            _lost[piece.Key] = _lost.GetValueOrDefault(piece.Key) | 1 << Piece.Part(body.Key);
            Leave(piece);
        }
        // Once more after the last of them has come to rest.
        changed |= _moving || eyes.Length != _eyes.Count;
        for (int i = 0; i < eyes.Length && !changed; i++) changed = eyes[i].DistanceSquaredTo(_eyes[i]) > Step * Step;
        if (!changed) return;
        _moving = rubble.Moving > 0;
        _eyes.Clear();
        foreach (var eye in eyes) _eyes.Add(eye);
        foreach (var heap in _heaps.Values) heap.Count = 0;
        foreach (ref readonly var stone in rubble.Stones)
        {
            ref readonly var body = ref rubble.Solids.Bodies[stone.Body];
            var piece = _pieces[body.Piece];
            float reach = Range(_shapes[piece.Shape], piece.Size) + Step;
            bool near = false;
            foreach (var eye in eyes) near |= eye.DistanceSquaredTo(stone.At) < reach * reach;
            if (!near) continue;
            var turn = stone.Turn * body.Pose.Basis.Transposed();
            var at = piece.Pose.Origin;
            // Its grain stays what it was at the old place.
            float own = Mathf.PosMod(at.X * .7131f + at.Z * .3917f, 1);
            Gather(piece.Shape).Add(turn * piece.Pose.Basis, stone.At + turn * (at - body.Pose.Origin), piece.Ground with { A = -(Piece.Part(body.Key) + 1 + .999f * own) });
        }
        foreach (var heap in _heaps.Values) heap.Commit();
    }

    private Heap Gather(int shape)
    {
        if (_heaps.TryGetValue(shape, out var heap)) return heap;
        var copies = new MultiMesh { TransformFormat = MultiMesh.TransformFormatEnum.Transform3D, UseCustomData = true, Mesh = Mesh(_shapes[shape]) };
        AddChild(new MultiMeshInstance3D { Name = "moved_" + _shapes[shape].Name, Multimesh = copies, MaterialOverride = Paints.Value.Hard, LodBias = .4f });
        return _heaps[shape] = new(copies);
    }

    // Tell the batches of a piece which of its fragments are gone.
    private void Leave(in Piece piece)
    {
        var at = piece.Pose.Origin;
        if (!_squares.TryGetValue(((int)Floor(at.X / Region), (int)Floor(at.Z / Region)), out var square) || square.Root == null) return;
        for (int i = 0; i < square.Hung; i++)
        {
            var lot = square.Lots[i];
            if (lot.Pieces[0].Shape != piece.Shape) continue;
            uint key = piece.Key;
            int k = Array.FindIndex(lot.Pieces, other => other.Key == key);
            if (k >= 0) Put(((MultiMeshInstance3D)square.Root.GetChild(i)).Multimesh, k, piece, lot.Middle);
        }
    }

    private void Put(MultiMesh copies, int i, in Piece piece, Vector3 middle)
    {
        int lost = _lost.GetValueOrDefault(piece.Key);
        var pose = piece.Pose with { Origin = piece.Pose.Origin - middle };
        if (copies.UseCustomData) copies.SetInstanceCustomData(i, piece.Ground with { A = lost });
        else
        {
            copies.SetInstanceColor(i, piece.Ground with { A = 1 });
            // The bank of soil at its foot goes with the block that it lay against.
            if ((lost & 1) != 0) pose.Basis = pose.Basis.Scaled(Vector3.One * .0001f);
        }
        copies.SetInstanceTransform(i, pose);
    }
}
