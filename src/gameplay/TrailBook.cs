using static System.Numerics.BitOperations;

namespace Slipcrest.Gameplay;

/// <summary>Personal times are stored by machine, direction and road. Crew
/// stamps live only for this ride. No network input changes a local time.</summary>
internal sealed class TrailBook
{
    internal const int Most = 24;
    internal static readonly int Count = Trail.All.Length, All = (1 << Count) - 1;
    private const int Vehicles = 6;
    private const int Stamp = 189;
    internal readonly int[] Milliseconds = new int[Count * 2 * Vehicles];
    internal int Personal { get; private set; }
    internal int Crew { get; private set; }
    internal int Collected => PopCount((uint)Personal);
    internal int Joint => PopCount((uint)Crew);

    private static int Key(int id, bool reverse, int model) => (model * 2 + (reverse ? 1 : 0)) * Count + id;
    internal int Best(int id, bool reverse, int model) => Milliseconds[Key(id, reverse, model)];

    internal void Load(int[] times)
    {
        Array.Clear(Milliseconds);
        Personal = 0;
        // New tracks come last, so an older save has shorter rows of the same tracks.
        int row = times.Length / (2 * Vehicles);
        if (row == 0 || row > Count || times.Length % (2 * Vehicles) != 0) return;
        for (int i = 0; i < times.Length; i++)
        {
            if (times[i] is < 1000 or > 86_400_000) continue;
            Milliseconds[i / row * Count + i % row] = times[i];
            Personal |= 1 << (i % row);
        }
    }

    internal bool Record(TrailRun.Result finish, int model)
    {
        int at = Key(finish.Id, finish.Reverse, model);
        Crew |= 1 << finish.Id;
        int ms = (int)Math.Clamp(Math.Round(finish.Seconds * 1000), 1000, 86_400_000);
        if (Milliseconds[at] != 0 && Milliseconds[at] <= ms) return false;
        Milliseconds[at] = ms;
        Personal |= 1 << finish.Id;
        return true;
    }

    internal void StartRide() => Crew = 0;

    // Three spare bytes between the sixteenth course gate and the tag roster,
    // one bit for each trail. Relay the union so late joiners can catch up
    // even after another rider has left.
    internal void Advertise(Span<byte> packet)
    {
        for (int i = 0; i < 3; i++) packet[Stamp + i] = (byte)(Crew >> 8 * i);
    }

    internal void Merge(ReadOnlySpan<byte> packet, int available)
    {
        int bits = packet[Stamp] | packet[Stamp + 1] << 8 | packet[Stamp + 2] << 16;
        if ((bits & ~available) == 0) Crew |= bits;
    }
}
