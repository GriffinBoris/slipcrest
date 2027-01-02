using System.Runtime.InteropServices;
using Godot;

namespace Slipcrest.World;

// A guest plays ahead of the host and then plays the same ticks again from where the host
// is. Every stone goes back with the machine, so each of these ticks meets it in the same place.
internal sealed partial class Rubble
{
    // So many ticks after a push the host has told of it.
    private const int Patience = 3 * Every;
    private readonly List<(long Tick, Stone Before)> _past = [];
    private readonly List<(long Tick, Stone Stone)> _heard = [];
    private readonly Dictionary<int, long> _guessed = [];
    private readonly Dictionary<int, Stone> _known = [];

    /// <summary>The tick that a guest plays, and zero for everybody else.</summary>
    internal long Tick { get; set; }

    private void Remember(in Stone stone)
    {
        if (Tick > 0) _past.Add((Tick, stone));
    }

    private void Guess(int body)
    {
        if (Tick == 0) return;
        Remember(Read(body));
        _guessed[solids.Root(body)] = Tick;
    }

    /// <summary>The host had a stone like this after so many of its ticks.</summary>
    internal void Hear(long tick, in Stone stone) => _heard.Add((tick, stone));
    /// <summary>The tick of the host up to which there is nothing more to hear.</summary>
    internal long Heard { get; set; }

    /// <summary>Go back to one of the own ticks, which the host played as its tick number so
    /// and so many, and take over what it has told up to then.</summary>
    internal void Return(long tick, long host, float dt)
    {
        for (int i = _past.Count - 1; i >= 0 && _past[i].Tick > tick; i--) Put(_past[i].Before);
        _past.Clear();
        Tick = 0;
        int later = 0;
        foreach (var (then, stone) in _heard)
        {
            if (then > host)
            {
                CollectionsMarshal.AsSpan(_heard)[later++] = (then, stone);
                continue;
            }
            int root = solids.Root(stone.Body);
            _known[root] = stone;
            _guessed.Remove(root);
            Put(stone);
            for (long t = then; t < host && Moves(root); t++) Go(_slots[root], dt);
        }
        _heard.RemoveRange(later, _heard.Count - later);
        foreach (var (body, last) in _guessed)
        {
            // The host did not push this one.
            if (last + host - tick + Patience > Heard) continue;
            _guessed.Remove(body);
            Put(_known.TryGetValue(body, out var known) && !known.Moves ? known : Laid(body));
        }
    }
}
