using Godot;
using Slipcrest.Runtime;
using Slipcrest.Rendering.Effects;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Camera;

/// <summary>A 12-second rolling recording of displayed poses and visual samples.
/// Captures local poses for replay and exact live transforms for restoration.</summary>
public partial class ReplayHistory : RefCounted
{
    private const double Window = 12;
    private const double Interval = 1d / 30 - .0001;
    private const int Capacity = 362; // ceil(Window / Interval) + one spare
    private struct Frame
    {
        internal double Time;
        internal Transform3D[] Pose;
        internal (int, Vector4, float)[] Grime;
        internal ReplayParticles? Spray;
        internal GArray? Hunt;
        internal DesertFrame? Life;
        internal bool HasLife;
    }

    private readonly Frame[] _frames = new Frame[Capacity];
    private Node3D[] _nodes = [];
    private int[] _roots = [];
    private VehicleRig[] _rigs = [];
    private (int, Vector4, float)[] _worn = [];
    private int _start;
    private Transform3D[]? _live;
    public int Count { get; private set; }
    public bool Open => _live != null;
    public double First => Count == 0 ? 0 : _frames[_start].Time;
    public double Last => Count == 0 ? 0 : FrameAt(Count - 1).Time;

    private ref Frame FrameAt(int index) => ref _frames[(_start + index) % Capacity];
#if DEBUG
    public double TimeAt(int index) => FrameAt(index).Time;
#endif
    public ReplayParticles? Spray(int index) => FrameAt(index).Spray;

    // Capacity includes a spare, so writing the next slot cannot overwrite
    // any packet still visible to a replay seek.
    public ReplayParticles ParticleBuffer() => FrameAt(Count).Spray ??= new();
    public GArray Hunt(int index) => FrameAt(index).Hunt!;
    internal DesertFrame? Life(int index) => FrameAt(index).HasLife ? FrameAt(index).Life : null;
    public Vector3 Focus(int slot) => _nodes[_roots[slot]].Position;

    public void Reset()
    {
        // Release all scene bindings and references to hunt events. Retain
        // only the ring's own transform, life and particle buffers.
        Cut();
        _nodes = [];
        _roots = [];
        _rigs = [];
        _live = null;
        _start = Count = 0;
    }

    private void Expire()
    {
        ref var frame = ref _frames[_start];
        frame.Hunt = null;
        frame.HasLife = false;
        _start = (_start + 1) % Capacity;
        Count--;
    }

    public void Cut()
    {
        while (Count > 0) Expire();
    }

    private void Bind(GArray rigs)
    {
        var nodes = new List<Node3D>();
        _roots = new int[rigs.Count];
        for (int i = 0; i < rigs.Count; i++)
        {
            var rig = rigs[i].As<Node3D>();
            _roots[i] = nodes.Count;
            nodes.Add(rig);
            var parts = rig.FindChildren("*", "Node3D", true, false);
            // Rigid shadow meshes inherit the recorded parent pose.
            foreach (var child in parts)
                if (child is not GeometryInstance3D { CastShadow: GeometryInstance3D.ShadowCastingSetting.ShadowsOnly })
                    nodes.Add((Node3D)child);
        }
        _nodes = nodes.ToArray();
        _rigs = rigs.Select(rig => rig.As<Node3D>()).OfType<VehicleRig>().ToArray();
    }

    public bool Due(double time) => Count == 0 || time < Last || time - Last >= Interval;

    public void Record(double time, GArray rigs, ReplayParticles? spray, GArray hunt, LivingDesert? life)
    {
        if (_nodes.Length == 0) Bind(rigs);
        if (time < Last) Cut();
        if (!Due(time)) return;
        while (Count > 0 && (time - First > Window || Count == Capacity)) Expire();
        ref var frame = ref FrameAt(Count++);
        frame.Time = time;
        frame.Spray = spray;
        frame.Hunt = hunt;
        frame.HasLife = life != null;
        if (life != null) (frame.Life ??= new()).CopyFrom(life.Live);
        frame.Grime = Worn(frame.Grime);
        if (frame.Pose == null || frame.Pose.Length < _nodes.Length)
            frame.Pose = new Transform3D[_nodes.Length];
        for (int i = 0; i < _nodes.Length; i++)
        {
            var node = _nodes[i];
            var transform = node.Transform;
            // A detached pilot is top-level. Store it in the same reference
            // frame as a mounted pilot so a seek can cross the crash tick.
            if (node.TopLevel) transform = node.GetParent<Node3D>().GlobalTransform.AffineInverse() * transform;
            frame.Pose[i] = transform;
        }
    }

    private (int, Vector4, float)[] Worn((int, Vector4, float)[]? into)
    {
        if (into?.Length != _rigs.Length) into = new (int, Vector4, float)[_rigs.Length];
        for (int i = 0; i < into.Length; i++) into[i] = _rigs[i].Worn;
        return into;
    }

    private void Wear((int, Vector4, float)[] grime)
    {
        for (int i = 0; i < _rigs.Length; i++) _rigs[i].Worn = grime[i];
    }

    public void CaptureLive()
    {
        _worn = Worn(null);
        _live = new Transform3D[_nodes.Length];
        for (int i = 0; i < _nodes.Length; i++) _live[i] = _nodes[i].Transform;
    }

    public void RestoreLive()
    {
        if (_live == null) return;
        for (int i = 0; i < _nodes.Length; i++) _nodes[i].Transform = _live[i];
        Wear(_worn);
        _live = null;
    }

    public void DisplayPose(int a, int b, float blend)
    {
        if ((uint)a >= Count || (uint)b >= Count) return;
        var from = FrameAt(a).Pose;
        var to = FrameAt(b).Pose;
        for (int i = 0; i < _nodes.Length; i++)
        {
            var node = _nodes[i];
            var pose = from[i].InterpolateWith(to[i], blend);
            if (node.TopLevel) pose = node.GetParent<Node3D>().GlobalTransform * pose;
            node.Transform = pose;
        }
    }

    public int Seek(double cursor)
    {
        if (Count == 0) return -1;
        int lo = 0, hi = Count - 1;
        while (lo + 1 < hi)
        {
            int middle = (lo + hi) / 2;
            if (FrameAt(middle).Time < cursor) lo = middle;
            else hi = middle;
        }
        double span = FrameAt(hi).Time - FrameAt(lo).Time;
        double blend = span == 0 ? 0 : Math.Clamp((cursor - FrameAt(lo).Time) / span, 0, 1);
        DisplayPose(lo, hi, (float)blend);
        // Grains are compacted as they land. Interpolating their indices would
        // connect unrelated packets, so present the nearer sample unchanged.
        int near = blend < .5 ? lo : hi;
        Wear(FrameAt(near).Grime);
        return near;
    }
}
