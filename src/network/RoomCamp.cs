#nullable disable
using Godot;
using Slipcrest.Storage;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using FileAccess = Godot.FileAccess;
using System.Buffers.Binary;

namespace Slipcrest.Runtime;

public partial class RoomCamp : RefCounted
{
    public const int SIZE = 450;
    public const int CHUNK = 394;
    public const int LIMIT = 8;
    public const int CODEC = 0xD2;
    public const double SHALLOW = 2.8;
    // The upper bit of the chunk number selects half-float heights. Older
    // readers reject that number as out of range instead of decoding a bad bed.
    public const int WIDE = 0x80;
    public const double MAX_OFFSET = 16;
    public GDict outgoing = new GDict();
    private sealed record Transfer(Vector2I Key, byte Sequence, byte Side, bool Wide, byte[] Bytes)
    {
        public int Written;
    }
    private Transfer incoming;
    public int sweep = 0;
    public string profile = "";
    public bool reopen = false;
    public GDict saved = new GDict();
    public GDict delivered = new GDict();
    public int index = 0;
    public Vector2 anchor = Vector2.Zero;
    public double heading = 0.0;
    public double height = double.PositiveInfinity;

    public static string location(RideGame g)
    {
        return System.IO.Path.ChangeExtension(g.store_path, null) + "-island-camp.cfg";
    }

    public static byte[] read_world(RideGame g) => ReadWorld(g, out _, out _);

    internal int archive;

    private static bool Manifest(ConfigFile meta, string text)
    {
        if (!SettingsFile.Parse(meta, text)) return false;
        Variant raw = meta.GetValue("camp", "world", default(Variant));
        return raw.VariantType == Variant.Type.PackedByteArray && FriendLink.valid_world(raw.AsByteArray());
    }

    internal static byte[] ReadWorld(RideGame g, out int departure, out int slot)
    {
        departure = -1;
        slot = 0;
        string path = location(g);
        using var meta = new ConfigFile();
        using var store = new TrailStore(path);
        if (!SettingsFile.Read(path, text => Manifest(meta, text) &&
            FileAccess.FileExists(store.path_for(BinaryPrimitives.ReadInt32LittleEndian(
                meta.GetValue("camp", "world").AsByteArray()))), out _)) return [];
        byte[] settings = meta.GetValue("camp", "world").AsByteArray();
        slot = BinaryPrimitives.ReadInt32LittleEndian(settings);
        settings.AsSpan(0, 4).Clear();
        if (meta.GetValue("camp", "rain", false).AsBool()) settings[0] = 1;
        int start = meta.GetValue("camp", "departure", -1).AsInt32();
        if (Places.Has(start)) departure = start;
        return settings;
    }

    public bool save(RideGame g)
    {
        FriendRide s = g.session;
        if (((RoomRide)s).room.listed || ((RoomRide)s).room.you != 1 || !s.playing)
        {
            return false;
        }
        Machine m = g.riders[0].As<Machine>();
        Vector2 spot = new Vector2(m.p.X, m.p.Z);
        if (!g.inside_area(spot))
        {
            return false;
        }
        string path = location(g);
        using var store = new TrailStore(path);
        using var meta = new ConfigFile();
        // The old seed field already names an archive. Keep both generations
        // reachable until the new manifest has replaced the active one.
        int slot = 0;
        while (slot <= 999999 && FileAccess.FileExists(store.path_for(slot))) ++slot;
        if (slot > 999999) return false;
        var ride = (RoomRide)s;
        byte[] world = (byte[])ride.room.world.Clone();
        if (!FriendLink.valid_world(world)) return false;
        bool rain = FriendLink.Sky(world) == DesertSky.RAIN;
        BinaryPrimitives.WriteInt32LittleEndian(world, slot);
        using var marks = new GArray { new GArray { spot, Math.Atan2(m.basis.Z.X, m.basis.Z.Z), (double)m.p.Y } };
        if (!TrailArchive.Save(store.path_for(slot), TrailStore.MAGIC, (uint)slot, ride.ground.soil, marks, 0))
            return false;
        meta.Clear();
        meta.SetValue("camp", "world", world);
        if (rain) meta.SetValue("camp", "rain", true);
        if (RoomRide.UsesBeacon(g.site)) meta.SetValue("camp", "departure", g.site);
        if (!SettingsFile.Write(path, meta.EncodeToText(), text => Manifest(meta, text)))
        {
            DirAccess.RemoveAbsolute(ProjectSettings.GlobalizePath(store.path_for(slot)));
            return false;
        }
        int backup = -1;
        if (FileAccess.FileExists(path + ".bak"))
        {
            if (!Manifest(meta, FileAccess.GetFileAsString(path + ".bak"))) return true;
            backup = BinaryPrimitives.ReadInt32LittleEndian(meta.GetValue("camp", "world").AsByteArray());
        }
        TrailArchive.Prune(store.path_for(slot), 1, backup < 0 ? null : store.path_for(backup));
        return true;
    }

    public bool restore(Sand ground)
    {
        TrailStore store = new TrailStore(profile);
        if (!store.restore(ground, archive) || store.marks.Count != 1)
        {
            return false;
        }
        var mark = store.marks[0].AsGodotArray();
        anchor = mark[0].AsVector2();
        heading = mark[1].AsDouble();
        height = mark.Count > 2 ? mark[2].AsDouble() : double.PositiveInfinity;
        // Keep the footprint only. A late arrival needs the current surface
        // after wind and waves, and an evicted patch must stay gone.
        foreach (Variant key in ground.tiles.Keys) saved[key] = true;
        foreach (Variant key in ground.archived.Keys) saved[key] = true;
        return true;
    }

    // Use the existing short, unretained room beacon. Quantize signed height
    // with a square-root curve for fine tracks and keep tire compaction. Sparse
    // patches often fit at 128x128. Bound the cost of dense, churned ground.
    public static GArray encode(GArray layers)
    {
        foreach (int side in new int[] { 128, 64, 32, 24 })
        {
            Image heights = layers[0].As<Image>();
            Image density = layers[1].As<Image>();
            if (side != Sand.TILE)
            {
                heights = (Image)heights.Duplicate();
                density = (Image)density.Duplicate();
                heights.Resize(side, side, Image.Interpolation.Bilinear);
                density.Resize(side, side, Image.Interpolation.Bilinear);
            }
            int cells = side * side;
            float[] high = System.Runtime.InteropServices.MemoryMarshal.Cast<byte, float>(heights.GetData().AsSpan()).ToArray();
            bool wide = false;
            foreach (float h in high)
            {
                if (Math.Abs(h) > SHALLOW)
                {
                    wide = true;
                    break;
                }
            }
            // Preserve small ripples next to a deep trench without enlarging
            // regular track packets or changing the on-disk save.
            byte[] raw = Array.Empty<byte>();
            int start = cells * (wide ? 2 : 1);
            Array.Resize(ref raw, start + cells);
            byte[] pack = density.GetData();
            for (int i = 0; i < cells; i++)
            {
                float h = high[i];
                if (wide)
                {
                    BinaryPrimitives.WriteHalfLittleEndian(raw.AsSpan(i * 2), (Half)h);
                }
                else
                {
                    raw[i] = unchecked((byte)((int)Math.Round((double)(Math.Sign(h) * Math.Sqrt(Math.Abs(h) / SHALLOW) * 127.0), MidpointRounding.AwayFromZero)));
                }
                raw[start + i] = (byte)(pack[i] & 0xf0);
            }
            byte[] data = GD.Compress(raw, FileAccess.CompressionMode.Zstd);
            if (data.Length <= CHUNK * LIMIT)
            {
                return new GArray { side, data, wide ? WIDE : 0 };
            }
        }
        return new GArray();
    }

    public void forget(int id)
    {
        outgoing.Remove(id);
        delivered.Remove(id);
    }

    public byte[] extend(RoomRide session, byte[] @out)
    {
        if (!reopen || saved.Count == 0 || session.peers.Count == 0)
        {
            return @out;
        }
        GArray peers = new GArray(session.peers.Keys);
        int id = peers[index % peers.Count].AsInt32();
        index += 1;
        if (!delivered.ContainsKey(id))
        {
            delivered[id] = new GDict();
            outgoing.Remove(id);
        }
        GDict sent = delivered[id].AsGodotDictionary();
        Vector3 at = session.peers[id].As<RoomRider>().model.p;
        Vector2I center = new((int)Math.Floor(at.X / Sand.SPAN), (int)Math.Floor(at.Z / Sand.SPAN));
        if (outgoing.TryGetValue(id, out var pending) &&
            (pending.AsGodotArray()[0].AsVector2I() - center).LengthSquared() > 100)
            outgoing.Remove(id);
        if (!outgoing.ContainsKey(id))
        {
            // Send every nearby patch once before repeating a complete
            // transfer. Two retries cover dropped or out-of-order chunks.
            const int attempts = 3;
            int best = attempts * 101;
            Vector2I key = center;
            for (int z = -10; z < 11; z++)
            {
                for (int x = -10; x < 11; x++)
                {
                    int dist = x * x + z * z;
                    if (dist > 100) continue;
                    Vector2I candidate = center + new Vector2I(x, z);
                    if (!saved.ContainsKey(candidate)) continue;
                    int rank = sent.GetValueOrDefault(candidate, 0).AsInt32() * 101 + dist;
                    if (rank >= best) continue;
                    key = candidate;
                    best = rank;
                }
            }
            if (best == attempts * 101)
            {
                return @out;
            }
            using var layers = session.ground.read_patch(key);
            if (layers.Count == 0)
            {
                saved.Remove(key);
                return @out;
            }
            GArray encoded = encode(layers);
            if (encoded.Count == 0)
            {
                return @out;
            }
            sweep = (sweep + 1) & 255;
            outgoing[id] = new GArray { key, encoded[0], encoded[1], 0, sweep, encoded[2] };
        }
        GArray tx = outgoing[id].AsGodotArray();
        byte[] data = tx[2].AsByteArray();
        int n = tx[3].AsInt32();
        Array.Resize(ref @out, SIZE);
        BinaryPrimitives.WriteUInt16LittleEndian(@out.AsSpan(42), (ushort)id);
        BinaryPrimitives.WriteInt16LittleEndian(@out.AsSpan(44), (short)tx[0].AsVector2I().X);
        BinaryPrimitives.WriteInt16LittleEndian(@out.AsSpan(46), (short)tx[0].AsVector2I().Y);
        BinaryPrimitives.WriteUInt32LittleEndian(@out.AsSpan(4), session.room.Signature());
        @out[49] = (byte)CODEC;
        @out[50] = tx[1].As<byte>();
        @out[51] = (byte)(n | tx[5].AsInt32());
        BinaryPrimitives.WriteUInt16LittleEndian(@out.AsSpan(52), (ushort)data.Length);
        @out[54] = tx[4].As<byte>();
        for (int j = 0; j < Math.Min(CHUNK, data.Length - n * CHUNK); j++)
        {
            @out[56 + j] = data[n * CHUNK + j];
        }
        return @out;
    }

    public void queued(byte[] packet)
    {
        if (packet.Length != SIZE) return;
        int id = BinaryPrimitives.ReadUInt16LittleEndian(packet.AsSpan(42));
        if (!outgoing.TryGetValue(id, out var pending)) return;
        var tx = pending.AsGodotArray();
        if (packet[54] != tx[4].AsByte() || (packet[51] & ~WIDE) != tx[3].AsInt32()) return;
        int next = tx[3].AsInt32() + 1;
        tx[3] = next;
        if (next * CHUNK < BinaryPrimitives.ReadUInt16LittleEndian(packet.AsSpan(52))) return;
        var sent = delivered[id].AsGodotDictionary();
        sent[tx[0]] = sent.GetValueOrDefault(tx[0], 0).AsInt32() + 1;
        outgoing.Remove(id);
    }

    public void receive(RideGame g, int id, byte[] packet)
    {
        RoomLink room = ((RoomRide)g.session).room;
        if (packet.Length != SIZE || id != 1 || room.listed || BinaryPrimitives.ReadUInt16LittleEndian(packet.AsSpan(42)) != room.you || packet[49] != CODEC)
        {
            return;
        }
        Vector2I key = new Vector2I((int)BinaryPrimitives.ReadInt16LittleEndian(packet.AsSpan(44)), (int)BinaryPrimitives.ReadInt16LittleEndian(packet.AsSpan(46)));
        Sand terrain = g.sand;
        Vector2 point = ((Vector2)key + new Vector2(.5f, .5f)) * (float)Sand.SPAN;
        Machine m = g.riders[0].As<Machine>();
        if (point.DistanceTo(new Vector2(m.p.X, m.p.Z)) > 64.0 || !g.inside_area(point))
        {
            return;
        }
        if (terrain.tiles.ContainsKey(key) || terrain.archived.ContainsKey(key) || saved.ContainsKey(key))
        {
            return;
        }
        byte side = packet[50];
        bool wide = (packet[51] & WIDE) != 0;
        int n = packet[51] & ~WIDE;
        ushort count = BinaryPrimitives.ReadUInt16LittleEndian(packet.AsSpan(52));
        if (!new GArray { 128, 64, 32, 24 }.Contains(side) || count < 1 || count > CHUNK * LIMIT || n * CHUNK >= count)
        {
            return;
        }
        // Packed arrays crossing a Variant boundary are copied in C#. Keep a
        // single bounded buffer until every chunk of the same patch arrives.
        if (n == 0) incoming = new Transfer(key, packet[54], side, wide, new byte[count]);
        var transfer = incoming;
        if (transfer == null || transfer.Key != key || transfer.Sequence != packet[54] ||
            transfer.Side != side || transfer.Wide != wide || transfer.Bytes.Length != count ||
            transfer.Written != n * CHUNK) return;

        byte[] bytes = transfer.Bytes;
        int length = Math.Min(CHUNK, count - transfer.Written);
        packet.AsSpan(56, length).CopyTo(bytes.AsSpan(transfer.Written));
        transfer.Written += length;
        if (transfer.Written < count) return;
        incoming = null;
        int cells = side * side;
        int start = cells * (wide ? 2 : 1);
        byte[] raw = GD.Decompress(bytes, start + cells, FileAccess.CompressionMode.Zstd);
        if (raw.Length != start + cells)
        {
            return;
        }
        Image patch = Image.CreateEmpty(side, side, false, Image.Format.Rf);
        Image density = Image.CreateFromData(side, side, false, Image.Format.R8, raw[start..]);
        for (int i = 0; i < cells; i++)
        {
            double h = default;
            if (wide)
            {
                h = (double)BinaryPrimitives.ReadHalfLittleEndian(raw.AsSpan(i * 2));
                if (!double.IsFinite(h) || Math.Abs(h) > MAX_OFFSET)
                {
                    return;
                }
            }
            else
            {
                double q = Math.Clamp((sbyte)raw[i] / 127.0, -1.0, 1.0);
                h = q * Math.Abs(q) * SHALLOW;
            }
            patch.SetPixel(i % side, i / side, new Color((float)h, 0.0f, 0.0f));
        }
        if (side < Sand.TILE)
        {
            patch.Resize(Sand.TILE, Sand.TILE, Image.Interpolation.Bilinear);
            density.Resize(Sand.TILE, Sand.TILE, Image.Interpolation.Bilinear);
        }
        // Validate after resizing, since a coarse cell can overlap rock.
        var samples = patch.GetData();
        var values = System.Runtime.InteropServices.MemoryMarshal.Cast<byte, float>(samples.AsSpan());
        for (int i = 0; i < values.Length; ++i)
        {
            var cell = key * Sand.TILE + new Vector2I(i % Sand.TILE, i / Sand.TILE);
            if (!terrain.soil.ValidSurface(cell, ref values[i])) return;
        }
        patch.SetData(Sand.TILE, Sand.TILE, false, Image.Format.Rf, samples);
        terrain.get_tile(key).CopyFrom(patch);
        terrain.packing[key].As<Image>().CopyFrom(density);
        saved[key] = true;
    }
}
