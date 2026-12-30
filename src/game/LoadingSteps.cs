namespace Slipcrest.Runtime;

// A step can yield while a worker, a resource request or a draw is outstanding.
// Only completed work earns progress. The caller advances once per frame.
internal sealed class LoadingSteps
{
    private readonly Queue<(string Label, int Weight, Func<bool> Poll)> _steps = [];
    private int _total, _done;
    private float _partial;

    internal string Label => _steps.Count == 0 ? "" : _steps.Peek().Label;
    internal float Progress => _total == 0 ? 1 : (_done + _partial) / _total;

    internal void Report(int completed, int total)
    {
        if (total > 0) _partial = _steps.Peek().Weight * (float)completed / total;
    }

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
        _partial = 0;
        _steps.Dequeue();
        _done += step.Weight;
        return _steps.Count == 0;
    }
}
