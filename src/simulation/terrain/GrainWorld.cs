using Godot;

namespace Slipcrest.Simulation.Terrain;

/// <summary>
/// Dense component columns. Slots are transient and iterated in launch order
/// so a later impact sees the sand deposited by earlier packets this tick.
/// Only explicit script handles (loading or inspecting a parcel) need mirroring.
/// </summary>
public partial class GrainWorld : RefCounted
{
    internal Motion[] Movement = new Motion[128];
    internal Load[] Loads = new Load[128];
    private Parcel?[] _handles = new Parcel?[128];
    internal int Count;
    public int size() => Count;
    public bool is_empty() => Count == 0;
    public void clear() => Trim(0);

    private int Allocate()
    {
        if (Count == Movement.Length)
        {
            Array.Resize(ref Movement, Count * 2);
            Array.Resize(ref Loads, Count * 2);
            Array.Resize(ref _handles, Count * 2);
        }
        return Count++;
    }

    public void Launch(Vector3 pos, Vector3 velocity, double amount, Vector2 spread, double clock, double damp, double fine)
    {
        int i = Allocate();
        Movement[i] = new Motion { Position = pos, Velocity = velocity, Update = clock };
        Loads[i] = new Load { Amount = amount, Spread = spread, Moisture = damp, Fineness = fine };
    }

    public void append(Parcel p)
    {
        int i = Allocate();
        Movement[i] = p.Motion;
        Loads[i] = p.Load;
        _handles[i] = p;
    }

    internal void Add(Motion motion, Load load)
    {
        int i = Allocate();
        Movement[i] = motion;
        Loads[i] = load;
    }

    internal void Keep(int i, int dest)
    {
        if (_handles[i] is { } handle)
        {
            handle.Motion = Movement[i];
            handle.Load = Loads[i];
        }
        if (i == dest) return;
        _handles[dest] = _handles[i];
        Movement[dest] = Movement[i];
        Loads[dest] = Loads[i];
    }

    internal void Trim(int count)
    {
        Array.Clear(_handles, count, Count - count);
        Count = count;
    }

    private Parcel View(int i) => new() { Motion = Movement[i], Load = Loads[i] };
    public Parcel front() => _handles[0] ??= View(0);
    public Parcel back() => _handles[Count - 1] ??= View(Count - 1);
    public Godot.Collections.Array<Parcel> Snapshot()
    {
        var entries = new Godot.Collections.Array<Parcel>();
        for (int i = 0; i < Count; ++i) entries.Add(View(i));
        return entries;
    }
}
