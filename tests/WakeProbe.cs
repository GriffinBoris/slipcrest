using System.Diagnostics;
using Godot;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Runtime;

namespace Slipcrest.Tests;

// Inspect the production pulse stream without drawing a viewport or reading
// back thousands of floats for each assertion.
public partial class WakeProbe : RefCounted
{
    private readonly WakeHistory _history = new();
    // One pixel per metre, over two kilometres of water.
    private const int Wide = 2048;
    private readonly float[] _batch = new float[WakeHistory.Batch * WakeHistory.Stride];
    public int Count => _history.Count;
    public int Active { get; private set; }
    public double WriteMicroseconds { get; private set; }
    public long Allocated { get; private set; }

    public double Speed(double depth) => WakeHistory.Celerity(depth);
    public void Clear() => _history.Clear();

    public bool Sample(Machine rider, double time, int copies)
    {
        if (!_history.Due(time)) return false;
        for (int i = 0; i < copies; ++i) _history.Sample(rider.physics, rider.sand.soil);
        return true;
    }

    public int Read(double time) => Active = _history.Write(time, _batch, Vector2.Zero, new(Wide, Wide), 1);

    public Vector4 Pulse(int index)
    {
        if (index < 0 || index >= Active) return default;
        int k = index * WakeHistory.Stride + 12;
        return new(_batch[k], _batch[k + 1], _batch[k + 2], _batch[k + 3]);
    }

    public Vector2 Center(int index)
    {
        if (index < 0 || index >= Active) return default;
        int k = index * WakeHistory.Stride;
        return new Vector2(_batch[k + 3], _batch[k + 7]) - Vector2.One * Wide * .5f;
    }

    public void Profile(Machine rider, double first)
    {
        const int samples = 240;
        Sample(rider, first, 10);
        Read(first);
        _ = Stopwatch.GetTimestamp();
        long begin = GC.GetAllocatedBytesForCurrentThread();
        long stamp = Stopwatch.GetTimestamp();
        for (int i = 1; i <= samples; ++i)
        {
            double t = first + i / (double)WakeHistory.Rate;
            Sample(rider, t, 10);
            Read(t);
        }
        WriteMicroseconds = Stopwatch.GetElapsedTime(stamp).TotalMicroseconds / samples;
        Allocated = GC.GetAllocatedBytesForCurrentThread() - begin;
    }
}
