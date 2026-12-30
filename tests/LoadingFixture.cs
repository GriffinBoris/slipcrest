using Godot;
using Slipcrest.Runtime;
using Slipcrest.Rendering.Terrain;

namespace Slipcrest.Tests;

public partial class LoadingFixture : RefCounted
{
    private readonly LoadingSteps _steps = new();
    public string Step => _steps.Label;
    public float Progress => _steps.Progress;
    public string Trace { get; private set; } = "";
    public bool ReadyToDraw { get; set; }
    public bool Advance() => _steps.Advance();

    // Never keep an instance across a collection. The finalizer releasing
    // the previous script owner used to race the next native binding.
    [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.NoInlining)]
    private static void Construct() => GC.KeepAlive(new Machine());

    public bool ScriptLifetime()
    {
        for (int i = 0; i < 512; ++i)
        {
            Construct();
            GC.Collect(0, GCCollectionMode.Forced, true);
            Thread.SpinWait(i % 100 * 10);
        }
        GC.WaitForPendingFinalizers();
        return ResourceLoader.HasCached("res://src/simulation/vehicles/Machine.cs");
    }

    // Count work, not elapsed time. Empty squares need no renderer.
    public int[] PreviewWork()
    {
        int cells = 0;
        var source = new PlantBlocks(1, 10, 35, 0, 1, false, (_, _) => cells++);
        var parent = new Node3D();
        var view = new PlantView(parent, 1, new ShaderMaterial());
        Vector2 a = new(1000, 0), b = new(-1000, 0);
        var pair = new PlantPreview(a, b);
        view.Sync(source, Vector2.Zero, preview: pair);
        int first = cells;
        for (int i = 0; i < 5; ++i) view.Sync(source, Vector2.Zero, preview: pair);
        var next = source.Hold(new(100, 0));
        var previous = source.Hold(new(-100, 0));
        int warmed = next.Next + previous.Next;
        source.Release(new(100, 0));
        source.Release(new(-100, 0));
        cells = 0;
        view.Sync(source, a, preview: new(Vector2.Zero, a * 2));
        int jump = cells;
        int references = next.Views + previous.Views;
        cells = 0;
        view.Sync(source, a);
        int settled = cells;
        view.Clear();
        parent.Free();
        return [first, warmed, jump, references, settled, next.Views];
    }

    public void Begin()
    {
        _steps.Add("prepare", 2, () => Trace += "a");
        _steps.Add("draw", 5, () =>
        {
            _steps.Report(2, 5);
            return ReadyToDraw;
        });
        _steps.Add("finish", 1, () => Trace += "b");
    }
}
