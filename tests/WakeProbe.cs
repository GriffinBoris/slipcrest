using System.Diagnostics;
using Godot;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Runtime;
using Slipcrest.Simulation.Vehicles;

namespace Slipcrest.Tests;

// Inspect the production strokes without drawing a viewport or reading back
// thousands of floats for each assertion.
public partial class WakeProbe : RefCounted
{
    private const int Side = 768;
    private const float Pitch = 6;
    private readonly WakeHistory _history = new();
    private readonly float[] _batch = new float[WakeHistory.Batch * WakeHistory.Stride];
    private readonly float[] _flight = new float[WakeHistory.Sheets * WakeHistory.SheetStride];
    private Vector2 _center;
    public int Count => _history.Count;
    public int Active { get; private set; }
    public int Limit => WakeHistory.Batch;
    public double WriteMicroseconds { get; private set; }
    public long Allocated { get; private set; }

    public double Speed(double depth, double length) => WakeHistory.Celerity(depth, length);
    public void Clear() => _history.Clear();

    public bool Sample(Machine rider, double time, int copies)
    {
        if (!_history.Due(time)) return false;
        for (int i = 0; i < copies; ++i) _history.Sample(rider.physics, rider.sand.soil, i);
        return true;
    }

    public int Read(double time, Vector2 center)
    {
        _center = center;
        return Active = _history.Write(time, _batch, center, Side, Pitch);
    }

    public int Throw(double time) => _history.Throw(time, _flight);

    /// <summary>Age, wave height, hole and foam at the newer end of a stroke.</summary>
    public Vector4 Stroke(int index)
    {
        if (index < 0 || index >= Active) return default;
        int k = index * WakeHistory.Stride;
        static float Last(float x) => (x % 4096) / 4095;
        return new(_batch[k + 7], Last(_batch[k + 8]), Last(_batch[k + 9]), Last(_batch[k + 10]));
    }

    public float Silt(int index) => _batch[index * WakeHistory.Stride + 11] % 4096 / 4095 * 4;
    public bool Finite() => _batch.AsSpan(0, Active * WakeHistory.Stride).IndexOfAnyExceptInRange(-1e7f, 2e7f) < 0;

    public Vector2 End(int index)
    {
        if (index < 0 || index >= Active) return default;
        int k = index * WakeHistory.Stride;
        return new Vector2(_batch[k + 1] - Side / 2, _batch[k + 5] - Side / 2) / Pitch + _center;
    }

    /// <summary>What one machine does to the water now: wave, hole, foam, fan,
    /// its reach and height, jet, its height. One row per tire, then the frame.</summary>
    public Godot.Collections.Array Splashes(Machine rider)
    {
        Span<Stir> stirs = stackalloc Stir[VehicleDynamics.Stirrers];
        rider.physics.Stirs(rider.sand.soil, stirs);
        var rows = new Godot.Collections.Array();
        foreach (ref readonly var stir in stirs)
        {
            var s = Splash.From(stir);
            rows.Add(new float[] { s.Wave, s.Hole, s.Foam, s.Fan, s.Out, s.Up, s.Jet, s.Rise, (float)stir.Draft, (float)stir.Heap });
        }
        return rows;
    }

    public void Profile(Machine rider, double first)
    {
        const int samples = 240;
        var center = new Vector2(rider.p.X, rider.p.Z);
        Sample(rider, first, 10);
        Read(first, center);
        Throw(first);
        _ = Stopwatch.GetTimestamp();
        long begin = GC.GetAllocatedBytesForCurrentThread();
        long stamp = Stopwatch.GetTimestamp();
        for (int i = 1; i <= samples; ++i)
        {
            double t = first + i / (double)WakeHistory.Rate;
            Sample(rider, t, 10);
            Read(t, center);
            Throw(t);
        }
        WriteMicroseconds = Stopwatch.GetElapsedTime(stamp).TotalMicroseconds / samples;
        Allocated = GC.GetAllocatedBytesForCurrentThread() - begin;
    }
}
