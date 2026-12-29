using Godot;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;
using GDictionary = Godot.Collections.Dictionary;

namespace Slipcrest.Gameplay;

// Fields 42–47 and the extension starting at 49 are also used for terrain
// repair and checkpoint fragments. The district appends data from byte 216.
public partial class ChallengeSession
{
    private const int Bytes = 316, MaxGates = 16;
    private const byte Extension = 0xb8;
    public int Owner { get; set; }
    public long Serial { get; set; }
    public Vector2 Start { get; set; }
    public Vector2 Goal { get; set; }
    public bool Marking { get; set; }
    public bool Playing { get; set; }
    public bool Invitation { get; private set; }
    public bool Countdown { get; private set; }
    public bool RingScores { get; private set; }
    public GDictionary Pins { get; } = new();

    private static void PutPoint(Span<byte> at, Vector2 point)
    {
        WriteSingleLittleEndian(at, point.X);
        WriteSingleLittleEndian(at[4..], point.Y);
    }

    private static Vector2 Point(ReadOnlySpan<byte> at) => new(ReadSingleLittleEndian(at), ReadSingleLittleEndian(at[4..]));

    private static bool Inside(Vector2 point, Vector2 center, double extent)
    {
        var d = (point - center).Abs();
        return point.IsFinite() && Max(d.X, d.Y) < extent;
    }

    public byte[] Beacon(uint magic, double time, int livery, int me, int name, bool pinned, Vector2 pin)
    {
        var packet = new byte[Bytes];
        Span<byte> data = packet;
        WriteUInt32LittleEndian(data, magic);
        WriteSingleLittleEndian(data[4..], (float)Mathf.PosMod(time, 720.0));
        WriteUInt16LittleEndian(data[8..], (ushort)Owner);
        WriteUInt32LittleEndian(data[10..], (uint)Serial);
        data[14] = (byte)_mode;
        data[15] = (byte)_stage;
        data[16] = Playing ? (byte)1 : (byte)0;
        WriteSingleLittleEndian(data[17..], (float)Min(150, Elapsed));
        WriteSingleLittleEndian(data[21..], (float)Score);
        PutPoint(data[25..], Start);
        PutPoint(data[33..], Goal);
        data[41] = (byte)livery;
        data[48] = (byte)Clamp(Round(TrapMph, MidpointRounding.AwayFromZero), 0, 255);
        data[49] = Extension;
        data[50] = (byte)name;
        if (pinned)
        {
            data[51] = 1;
            PutPoint(data[52..], pin);
        }
        if (Owner != me) return packet;
        if (_mode == Mode.Course)
        {
            int count = Min(Gates.Length, MaxGates);
            data[60] = (byte)count;
            for (int i = 0; i < count; i++) PutPoint(data[(61 + 8 * i)..], Gates[i]);
        }
        if (_mode is Mode.Tag or Mode.Infection)
        {
            WriteUInt16LittleEndian(data[192..], (ushort)Carrier);
            foreach (var row in Sick)
            {
                if (data[194] >= Capacity) break;
                WriteUInt16LittleEndian(data[(195 + data[194] * 2)..], (ushort)row.Key.AsInt32());
                data[194]++;
            }
        }
        return packet;
    }

    public static Vector2[] Course(byte[] data, Vector2 center, double extent)
    {
        if (data.Length != Bytes || data[49] != Extension || data[60] > MaxGates) return [];
        var points = new Vector2[data[60]];
        for (int i = 0; i < points.Length; i++)
        {
            var p = Point(data.AsSpan(61 + 8 * i));
            if (!Inside(p, center, extent)) return [];
            points[i] = p;
        }
        return points;
    }

    private void Tags(ReadOnlySpan<byte> data, GDictionary seats)
    {
        if (data[49] != Extension || data[194] > Capacity) return;
        int carrier = ReadUInt16LittleEndian(data[192..]);
        Carrier = seats.ContainsKey(carrier) ? carrier : 0;
        Sick.Clear();
        for (int i = 0; i < data[194]; i++)
        {
            int id = ReadUInt16LittleEndian(data[(195 + 2 * i)..]);
            if (seats.ContainsKey(id)) Sick[id] = true;
        }
    }

    // Only roster members on this connection can advertise or complete a round.
    // A new invitation must pass all checks before the current round is cleared.
    public void Receive(byte[] packet, int id, GDictionary seats, bool district, Vector2 center, double extent, bool flooded)
    {
        Invitation = Countdown = RingScores = false;
        if (packet.Length != Bytes || !seats.ContainsKey(id)) return;
        ReadOnlySpan<byte> data = packet;
        if (data[49] == Extension)
        {
            var pin = Point(data[52..]);
            if (data[51] == 1 && Inside(pin, center, extent)) Pins[id] = pin;
            else Pins.Remove(id);
        }
        int host = ReadUInt16LittleEndian(data[8..]);
        long token = ReadUInt32LittleEndian(data[10..]);
        var mode = (Mode)data[14];
        var stage = (Stage)data[15];
        double time = ReadSingleLittleEndian(data[17..]), result = ReadSingleLittleEndian(data[21..]);
        if (Owner == id && host != id)
        {
            Reset(false);
            return;
        }
        if (host == 0 || token == 0 || mode > Mode.Heron || stage is < Stage.Open or > Stage.Results || data[16] > 1) return;
        if (!(time >= -4.1 && time <= 151 && result >= 0 && result < 4096)) return;
        if (district ? mode is not (Mode.Tag or Mode.Moto or Mode.Stunt) : mode == Mode.Moto) return;
        if (id == host)
        {
            // Simultaneous invitations choose the older seat. Preserve running rounds.
            if (Owner != 0 && Owner != host && (Owner < host || _stage != Stage.Open)) return;
            var start = Point(data[25..]);
            var goal = Point(data[33..]);
            if (!Inside(start, center, extent) || !Inside(goal, center, extent)) return;
            if (mode == Mode.Heron && (!flooded || start != HeronRun.Start || goal != HeronRun.Finish ||
                !HeronRun.Available(center, extent))) return;
            if (mode is Mode.Drag or Mode.Climb or Mode.Rescue or Mode.Course && start.DistanceTo(goal) < 30.47) return;
            if (Owner != host || Serial != token)
            {
                Vector2[] points = mode == Mode.Course ? Course(packet, center, extent) : [];
                if (mode == Mode.Course && points.Length == 0) return;
                Reset(false);
                Gates = points;
                Owner = host;
                Serial = token;
                _mode = mode;
                Start = start;
                Goal = goal;
                Invitation = stage == Stage.Open;
            }
            if (mode != _mode || stage < _stage || start != Start || goal != Goal) return;
            if (mode is Mode.Tag or Mode.Infection) Tags(data, seats);
            RingScores = district && mode == Mode.Tag;
            _syncAge = 0;
            if (_stage != stage && (stage == Stage.Countdown || _stage < Stage.Countdown || stage == Stage.Results))
            {
                Elapsed = time;
                Countdown = stage == Stage.Countdown;
            }
            _stage = stage;
        }
        if (host != Owner || token != Serial || mode != _mode) return;
        if (data[16] != 0)
        {
            Seen(id);
            if (!(district && mode == Mode.Tag && Roster.ContainsKey(id))) Roster[id] = result;
            Trap[id] = (int)data[48];
        }
        else Roster.Remove(id);
    }
}
