using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Buffers.Binary.BinaryPrimitives;
using static System.Math;
using Tiles = Godot.Collections.Dictionary;

namespace Slipcrest.Simulation.Multiplayer;

/// <summary>Low-frequency convergence for the tracks thinned by a busy room.</summary>
public partial class PatchRepair : RefCounted
{
    private const int Block = 32, Side = 11, Capacity = 192;
    private const float Step = (float)SoilGrid.Pitch * Block, Range = 55;
    private readonly Dictionary<Vector2I, double> _recent = new(Capacity);
    private readonly Vector2I[] _history = new Vector2I[Capacity];
    private int _oldest, _roundRobin, _last = -1, _row;
    public long Sequence { get; private set; }
    public int Source { get; private set; }
    public Vector2I Origin { get; private set; }
    public Image? Change { get; private set; }
    private Image? _density;
    public int Completed { get; private set; }
    public bool Active => _recent.Count > 0;

    private void Cancel()
    {
        Change?.Dispose();
        _density?.Dispose();
        Change = _density = null;
    }

    public void ForgetSource()
    {
        Cancel();
        Source = 0;
        _last = -1;
    }

    public void Touch(Vector2 at, double time)
    {
        var square = (Vector2I)(at / Step).Floor();
        if (Change != null && square * Block == Origin) Cancel();
        if (!_recent.ContainsKey(square))
        {
            if (_recent.Count == Capacity)
            {
                _recent.Remove(_history[_oldest]);
                _history[_oldest] = square;
                _oldest = (_oldest + 1) % Capacity;
            }
            else _history[_recent.Count] = square;
        }
        _recent[square] = time;
    }

    private static Vector2I Tile(Vector2I cell) => new(cell.X >> 7, cell.Y >> 7);
    private static Vector2 Center(Vector2I square) => ((Vector2)square + new Vector2(.5f, .5f)) * Step;
    private static int X(Vector2I cell, int i) => (cell.X & 127) + 1 + 3 * (i % Side);
    private static int Z(Vector2I cell, int i) => (cell.Y & 127) + 1 + 3 * (i / Side);

    // Select a recently disturbed, currently quiet block near this peer.
    // Sequence advances even when the peer is too far away to help.
    public byte[] Extend(byte[] packet, Tiles tiles, Tiles pressure, Vector3 target, double clock, uint magic, byte code)
    {
        ushort seq = (ushort)Sequence++;
        for (int attempt = 0; attempt < _recent.Count; ++attempt)
        {
            _roundRobin = (_roundRobin + 1) % _recent.Count;
            var square = _history[_roundRobin];
            if (clock - _recent[square] < .40 || Center(square).DistanceSquaredTo(new(target.X, target.Z)) > Range * Range) continue;
            var cell = square * Block;
            var key = Tile(cell);
            if (!tiles.TryGetValue(key, out var raster)) continue;
            var height = raster.As<Image>();
            var packing = pressure[key].As<Image>();
            Array.Resize(ref packet, 450);
            var data = packet.AsSpan();
            WriteInt16LittleEndian(data[42..], (short)square.X);
            WriteInt16LittleEndian(data[44..], (short)square.Y);
            WriteUInt16LittleEndian(data[46..], seq);
            data[49] = code;
            WriteUInt32LittleEndian(data[50..], magic);
            for (int i = 0; i < Side * Side; ++i)
            {
                int x = X(cell, i), z = Z(cell, i);
                SweepStream.HalfAt(data, 56 + 3 * i, height.GetPixel(x, z).R);
                data[58 + 3 * i] = (byte)packing.GetPixel(x, z).R8;
            }
            return packet;
        }
        return [];
    }

    public void Receive(byte[] packet, int sender, Vector3 focus, double clock, Tiles tiles, Tiles pressure)
    {
        if (packet.Length != 450) return;
        var data = packet.AsSpan();
        int seq = ReadUInt16LittleEndian(data[46..]);
        int distance = (seq - _last) & 65535;
        if (sender == Source && _last >= 0 && (distance == 0 || distance >= 32768)) return;
        var square = new Vector2I(ReadInt16LittleEndian(data[42..]), ReadInt16LittleEndian(data[44..]));
        double gap = Center(square).DistanceSquaredTo(new(focus.X, focus.Z));
        if (gap < 16 || gap > Range * Range || clock - _recent.GetValueOrDefault(square, -1) < .35) return;
        var cell = square * Block;
        var key = Tile(cell);
        if (!tiles.TryGetValue(key, out var raster)) return;
        var layer = raster.As<Image>();
        var pack = pressure[key].As<Image>();
        Span<Vector2> correction = stackalloc Vector2[Side * Side];
        bool changed = false;
        // Reject the whole sample before publishing or advancing the sequence.
        for (int i = 0; i < correction.Length; ++i)
        {
            int x = X(cell, i), z = Z(cell, i);
            double delta = (double)ReadHalfLittleEndian(data[(56 + 3 * i)..]) - layer.GetPixel(x, z).R;
            if (!double.IsFinite(delta) || Abs(delta) > 1) return;
            double d = data[58 + 3 * i] / 255.0 - pack.GetPixel(x, z).R;
            changed |= Abs(delta) > .002 || Abs(d) > .04;
            correction[i] = new((float)Clamp(delta * .57, -.045, .045), (float)(d * .52));
        }
        _last = seq;
        Source = sender;
        if (!changed) return;
        Cancel();
        Change = Image.CreateEmpty(Side, Side, false, Image.Format.Rf);
        _density = Image.CreateEmpty(Side, Side, false, Image.Format.Rf);
        for (int i = 0; i < correction.Length; ++i)
        {
            Change.SetPixel(i % Side, i / Side, new(correction[i].X, 0, 0));
            _density.SetPixel(i % Side, i / Side, new(correction[i].Y, 0, 0));
        }
        Change.Resize(33, 33, Image.Interpolation.Bilinear);
        _density.Resize(33, 33, Image.Interpolation.Bilinear);
        Origin = cell;
        _row = 0;
    }

    public bool Ready(Vector3 focus, bool resident)
    {
        if (Change == null) return false;
        if (resident && Center(Origin / Block).DistanceSquaredTo(new(focus.X, focus.Z)) >= 16) return true;
        Cancel();
        return false;
    }

    // Fade the error at the block's edge. Apply only two rows per tick so
    // neither the suspension nor the rendered surface sees a height step.
    public void ApplyRows(Image tile, Image pack)
    {
        if (Change == null || _density == null) return;
        for (int j = 0; j < 2; ++j, ++_row)
        {
            int y = (Origin.Y & 127) + _row;
            for (int i = 0; i < Block; ++i)
            {
                int x = (Origin.X & 127) + i;
                double fade = Min(1, Min(Min(i + 1, Block - i), Min(_row + 1, Block - _row)) * .33333);
                double h = tile.GetPixel(x, y).R + Change.GetPixel(i, _row).R * fade;
                double d = pack.GetPixel(x, y).R + _density.GetPixel(i, _row).R * fade;
                tile.SetPixel(x, y, new((float)h, 0, 0));
                pack.SetPixel(x, y, new((float)Clamp(d, 0, 1), 0, 0));
            }
        }
        if (_row < Block) return;
        ++Completed;
        Cancel();
    }
}
