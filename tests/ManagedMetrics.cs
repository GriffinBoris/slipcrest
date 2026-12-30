using Godot;
using System.Runtime.InteropServices;

namespace Slipcrest.Tests;

// This probe is compiled only for the editor and local benchmarks.
public partial class ManagedMetrics : RefCounted
{
    public long ThreadBytes => GC.GetAllocatedBytesForCurrentThread();
    public long AllocatedMiB => GC.GetTotalAllocatedBytes() >> 20;
    public long HeapMiB => GC.GetTotalMemory(forceFullCollection: false) >> 20;
    public int FullCollections => GC.CollectionCount(GC.MaxGeneration);

    // Wall time includes waiting for Metal and other processes. On the two
    // benchmark platforms record actual scheduled CPU time alongside it.
    [DllImport("libc")]
    private static extern int clock_gettime(int id, out Timespec time);
    private struct Timespec { public long Seconds, Nanoseconds; }
    private static long CpuUs()
    {
        int id = OperatingSystem.IsMacOS() ? 16 : OperatingSystem.IsLinux() ? 3 : -1;
        if (id < 0 || clock_gettime(id, out var time) != 0) return 0;
        return time.Seconds * 1000000 + time.Nanoseconds / 1000;
    }

    private readonly record struct Sample(long Cpu, long Bytes, long Allocated, long Pause, int Young, int Mid, int Full)
    {
        public static Sample Now() => new(CpuUs(), GC.GetAllocatedBytesForCurrentThread(),
            GC.GetTotalAllocatedBytes(), GC.GetTotalPauseDuration().Ticks, GC.CollectionCount(0), GC.CollectionCount(1), GC.CollectionCount(2));

        public string Since(Sample start) =>
            $"main {(Cpu - start.Cpu) / 1000.0:F2} ms {Bytes - start.Bytes} B all~{Allocated - start.Allocated} B gc {Young - start.Young}/{Mid - start.Mid}/{Full - start.Full} pause {(Pause - start.Pause) / 10000.0:F2} ms";
    }

    private Sample _step, _frame, _end;
    private long _bytes;
    public void StartStep() { _step = Sample.Now(); _bytes = 0; }
    public void StartFrame() => _frame = Sample.Now();
    public void EndFrame()
    {
        _end = Sample.Now();
        _bytes += _end.Bytes - _frame.Bytes;
    }
    public string FrameStats() => _end.Since(_frame);
    public string StepStats(int frames, int ticks, long physicsBytes) =>
        $"{_end.Since(_step)} frame {_bytes / frames} B tick {physicsBytes / Math.Max(1, ticks)} B other {(_bytes - physicsBytes) / frames} B";

    // Only for teardown after a fixture has released its last scene. Godot's
    // shutdown tracker uses weak references. A wrapper already waiting for
    // finalization can otherwise outlive the C# instance binding it releases.
    public void DrainFinalizers()
    {
        GC.Collect();
        GC.WaitForPendingFinalizers();
    }
}
