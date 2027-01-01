using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;

namespace Slipcrest.Simulation.Multiplayer;

public partial class SweepStream
{
    internal const int Window = 128;
    internal const double StepTime = 1.0 / 120;
    private const double SpanMetres = SoilGrid.Pitch * SoilGrid.Side;
    private const int Header = 5;
    // A room rider uses RoomContacts instead. Only allocate a batch for a pair.
    private byte[]? _batch;
    private int _used;
    public int Ticks { get; set; }
    public int Batches { get; private set; }
    public int Applied { get; private set; }
    public Godot.Collections.Dictionary History { get; } = new();

    // Settle before choosing the wind lane. Transmit its tile even on an empty
    // tick so a guest always applies the same erosion as the host.
    public void Finish(SandSimulation soil, Vector3 first, Vector3 second,
        bool storm, bool fronts, double offset)
    {
        soil.Settle(StepTime, 88, storm, fronts, offset, soil.WindSeed);
        var focus = soil.LocalLane % 2 == 0 ? second : first;
        var key = new Vector2I((int)Floor(focus.X / SpanMetres), (int)Floor(focus.Z / SpanMetres));
        soil.WindAt(key, 2);
        _batch ??= new byte[Steps * (Header + Stride * Capacity)];
        var dst = _batch.AsSpan(_used);
        int size = DrainInto(dst[Header..]);
        // Stones travel where a wheel has nothing to tell. One that finds no room gets the last
        // place of the next tick, and a wheel leaves no mark there.
        if (soil.Rubble is { } rubble)
        {
            int next = rubble.News(0);
            for (; next >= 0 && size < Stride * Capacity; size += Stride, next = rubble.News(next + 1)) StoneCode.Write(rubble, rubble.Tell(next), dst[(Header + size)..]);
            _places = next < 0 ? Capacity : Capacity - 1;
        }
        dst[0] = (byte)(size / Stride);
        WriteInt16LittleEndian(dst[1..], (short)key.X);
        WriteInt16LittleEndian(dst[3..], (short)key.Y);
        _used += Header + size;
        if (++Ticks % Steps != 0) return;
        if (History.Count >= Window) Overflow = true;
        else History[++Batches] = _batch.AsSpan(0, _used).ToArray();
        _used = 0;
    }

    public bool ReplayBatch(SandSimulation soil, int number, byte[] batch,
        bool storm, bool fronts, double offset)
    {
        if (Authority || number != Applied + 1 || Ticks % Steps != 0 || !ValidBatch(batch)) return false;
        int cursor = 0;
        while (cursor < batch.Length)
            cursor = ReplayStep(soil, batch, cursor, storm, fronts, offset);
        return true;
    }

    /// <summary>Hear of the stones in a batch. A guest plays ahead of the ground, so this
    /// does not wait until the ground is there.</summary>
    internal static void Listen(Rubble rubble, long number, ReadOnlySpan<byte> batch)
    {
        long tick = (number - 1) * Steps;
        for (int at = 0; at < batch.Length;)
        {
            int count = batch[at];
            at += Header;
            tick++;
            for (; count > 0; count--, at += Stride)
                if (batch[at + 29] == StoneCode.Kind && StoneCode.Read(rubble, batch[at..], out var stone)) rubble.Hear(tick, stone);
        }
        rubble.Heard = tick;
    }

    // Only accept prevalidated batches. No second interop copy per tire.
    internal int ReplayStep(SandSimulation soil, ReadOnlySpan<byte> batch, int cursor,
        bool storm, bool fronts, double offset)
    {
        var frame = batch[cursor..];
        var focus = new Vector2I(ReadInt16LittleEndian(frame[1..]), ReadInt16LittleEndian(frame[3..]));
        cursor += Header;
        for (int i = 0; i < frame[0]; i++, cursor += Stride)
            if (batch[cursor + 29] != StoneCode.Kind) Decode(soil, batch[cursor..]);
        soil.Settle(StepTime, 88, storm, fronts, offset, soil.WindSeed);
        soil.WindAt(focus, 2);
        if (++Ticks % Steps == 0) Applied++;
        return cursor;
    }
}
