using Godot;

namespace Slipcrest.Tests;

// This probe is compiled only for the editor and local benchmarks.
public partial class ManagedMetrics : RefCounted
{
    public long AllocatedMiB => GC.GetTotalAllocatedBytes() >> 20;
    public long HeapMiB => GC.GetTotalMemory(forceFullCollection: false) >> 20;
    public int FullCollections => GC.CollectionCount(GC.MaxGeneration);
}
