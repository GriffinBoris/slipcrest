using Godot;

namespace Slipcrest.Tests;

// This probe is compiled only for the editor and local benchmarks.
public partial class ManagedMetrics : RefCounted
{
    public long ThreadBytes => GC.GetAllocatedBytesForCurrentThread();
    public long AllocatedMiB => GC.GetTotalAllocatedBytes() >> 20;
    public long HeapMiB => GC.GetTotalMemory(forceFullCollection: false) >> 20;
    public int FullCollections => GC.CollectionCount(GC.MaxGeneration);

    // Only for teardown after a fixture has released its last scene. Godot's
    // shutdown tracker uses weak references. A wrapper already waiting for
    // finalization can otherwise outlive the C# instance binding it releases.
    public void DrainFinalizers()
    {
        GC.Collect();
        GC.WaitForPendingFinalizers();
    }
}
