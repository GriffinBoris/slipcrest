namespace Slipcrest.Runtime;

// A step can yield while a worker, a resource request or a draw is outstanding.
// Only completed work earns progress. The caller advances once per frame.
internal sealed class LoadingSteps
{
    private readonly Queue<(string Label, int Weight, Func<bool> Poll)> _steps = [];
    private int _total, _done;

    internal string Label => _steps.Count == 0 ? "" : _steps.Peek().Label;
    internal float Progress => _total == 0 ? 1 : (float)_done / _total;

    internal void Add(string label, int weight, Action work) =>
        Add(label, weight, () => { work(); return true; });

    internal void Add(string label, int weight, Func<bool> poll)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(weight);
        _steps.Enqueue((label, weight, poll));
        _total += weight;
    }

    internal bool Advance()
    {
        if (!_steps.TryPeek(out var step)) return true;
        if (!step.Poll()) return false;
        _steps.Dequeue();
        _done += step.Weight;
        return _steps.Count == 0;
    }
}
