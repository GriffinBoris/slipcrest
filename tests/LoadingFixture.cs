using Godot;
using Slipcrest.Runtime;

namespace Slipcrest.Tests;

public partial class LoadingFixture : RefCounted
{
    private readonly LoadingSteps _steps = new();
    public string Step => _steps.Label;
    public float Progress => _steps.Progress;
    public string Trace { get; private set; } = "";
    public bool ReadyToDraw { get; set; }
    public bool Advance() => _steps.Advance();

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
