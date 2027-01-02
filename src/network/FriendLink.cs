#nullable disable
using Godot;
using Slipcrest.Network;
using GArray = Godot.Collections.Array;
using System.Globalization;
using System.Buffers.Binary;

namespace Slipcrest.Runtime;

public partial class FriendLink : RefCounted
{
    public const int HELLO = 0;
    public const int WAIT = 1;
    public const int START = 2;
    public const int FRAME = 3;
    public const int IDLE = 4;
    public const int LEAVE = 5;
    public const int SOIL = 6;
    public const int BUILD = 7;
    // One guest on a trusted LAN or an encrypted Tailscale link. No discovery,
    // directory, port mapping or listener until the player explicitly creates a ride.
    // The invitation identifies a host. It is not encryption. The host must approve.
    public const int PORT = 42963;
    public const int VERSION = 9;
    // Update with incompatible survey or solver changes, even between releases.
    internal const ushort MapRevision = 6, PhysicsRevision = 9;
    internal uint Signature()
    {
        uint tag = 2166136261;
        foreach (char c in release) tag = unchecked((tag ^ c) * 16777619);
        return unchecked(((tag ^ MapRevision) * 16777619 ^ PhysicsRevision) * 16777619);
    }

    public byte[] revisions()
    {
        byte[] data = new byte[8];
        BinaryPrimitives.WriteUInt32LittleEndian(data, Signature());
        BinaryPrimitives.WriteUInt16LittleEndian(data.AsSpan(4), MapRevision);
        BinaryPrimitives.WriteUInt16LittleEndian(data.AsSpan(6), PhysicsRevision);
        return data;
    }
    internal const string Incompatible = "Game, map or physics version mismatch. Update both games.";
    public const int MTU = 1024;
    public const int HEADER = 20;
    public string release = ProjectSettings.GetSetting("application/config/version", "").AsString();
    public SandStream soil = new SandStream();
    public PacketPeerUdp socket;
    public bool hosting = false;
    public string phase = "";
    public string address = "";
    public int port = PORT;
    public string invite = "";
    public byte[] secret = Array.Empty<byte>();
    public byte[] ticket = Array.Empty<byte>();
    public byte[] mine = Array.Empty<byte>();
    public byte[] theirs = Array.Empty<byte>();
    public byte[] world = Array.Empty<byte>();
    public byte[] frame = Array.Empty<byte>();
    public bool paused = false;
    public string reason = "";
    public uint sent;
    public uint received;
    internal Func<byte[], byte[], bool> AcceptSnapshot;
    public int retry = 0;
    public int last_heard = 0;
    public int attempts = 0;

    public static string scope(string ip)
    {
        if (!System.Net.IPAddress.TryParse(ip, out _) || ip.Contains(":"))
        {
            return "";
        }
        string[] o = ip.Split(".");
        if (o.Length != 4)
        {
            return "";
        }
        int a = StringExtensions.ToInt(o[0]);
        int b = StringExtensions.ToInt(o[1]);
        if (a == 100 && b >= 64 && b <= 127)
        {
            return "mesh";
        }
        if (StringExtensions.ToInt(o[3]) == 255)
        {
            return "";
        }
        if (a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168))
        {
            return "lan";
        }
        return ip == "127.0.0.1" ? "test" : "";
    }

    public static GArray addresses()
    {
        GArray options = new GArray();
        foreach (string ip in IP.GetLocalAddresses())
        {
            var addressScope = scope(ip);
            if (addressScope == "mesh")
            {
                options.Insert(0, ip);
            }
            else if (addressScope == "lan")
            {
                options.Add(ip);
            }
        }
        return options;
    }

    public static string digits(string ip)
    {
        if (!System.Net.IPAddress.TryParse(ip, out var address) || address.AddressFamily != System.Net.Sockets.AddressFamily.InterNetwork)
            return "";
        return BinaryPrimitives.ReadUInt32BigEndian(address.GetAddressBytes()).ToString("D10", CultureInfo.InvariantCulture);
    }

    public static string unpack(string code)
    {
        if (code.Length != 16 || !code.All(char.IsAsciiDigit) ||
            !uint.TryParse(code.AsSpan(0, 10), NumberStyles.None, CultureInfo.InvariantCulture, out uint ip))
            return "";
        string address = $"{ip >> 24}.{(ip >> 16) & 255}.{(ip >> 8) & 255}.{ip & 255}";
        return scope(address) != "" ? address : "";
    }

    // Model, five workshop selections and four trim choices. Wire values index
    // local tables only. No engine objects or executable variants are decoded.
    private static readonly int[] TrimCounts = RideGame.FINISHES.Select(row => row.AsGodotArray().Count).ToArray();

    public static bool valid_ride(byte[] loadout)
    {
        if (loadout.Length != 10 || loadout[0] >= Machine.RATED_WATTS.Count)
        {
            return false;
        }
        for (int i = 0; i < 5; i++)
        {
            if (loadout[1 + i] >= Machine.PART_COUNTS[i].AsInt32())
            {
                return false;
            }
        }
        for (int i = 0; i < 4; i++)
        {
            if (loadout[6 + i] >= TrimCounts[i])
            {
                return false;
            }
        }
        return true;
    }

    public static bool valid_world(byte[] data)
    {
        return data.Length == 6 && BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(0)) <= 999999 && data[5] < 6;
    }

    internal static int Sky(byte[] world) => world[0] == 1 ? DesertSky.RAIN : world[5];

    // The public relay checks the first place IDs only. A room sends one of those
    // and names its real start in the beacon.
    internal int Launch(int site) => this is RoomLink ? Places.Relay : Places.Get(site).Id;

    public bool prepare_world(byte[] profile, int zone, int sky)
    {
        if ((uint)zone > byte.MaxValue || (uint)sky > byte.MaxValue) return false;
        // The directory still requires the original six-byte envelope, and knows six kinds of weather.
        // Rain travels as an ordinary day with a one in the field of the old seed, which is zero otherwise.
        bool rain = sky == DesertSky.RAIN;
        world = [(byte)(rain ? 1 : 0), 0, 0, 0, (byte)zone, (byte)(rain ? 0 : sky)];
        return valid_world(world) && valid_ride(profile);
    }

    public virtual bool host(string ip, byte[] profile, int zone, int sky)
    {
        if (string.IsNullOrEmpty(scope(ip)) || !prepare_world(profile, zone, sky))
        {
            return false;
        }
        socket = new PacketPeerUdp();
        if (socket.Bind(PORT, ip) != Error.Ok)
        {
            stop("Can't open that address. Try another connection.");
            return false;
        }
        hosting = true;
        mine = profile;
        secret = new Crypto().GenerateRandomBytes(4);
        int pin = (int)(BinaryPrimitives.ReadUInt32LittleEndian(secret.AsSpan(0)) % 1000000);
        BinaryPrimitives.WriteUInt32LittleEndian(secret.AsSpan(0), (uint)pin);
        invite = digits(ip) + string.Format(CultureInfo.InvariantCulture, "{0:D6}", pin);
        phase = "hosting";
        last_heard = (int)(long)Time.GetTicksMsec();
        return true;
    }

    public virtual bool join(string code, byte[] profile)
    {
        address = unpack(code);
        if (string.IsNullOrEmpty(address) || !valid_ride(profile))
        {
            stop("Check all four groups of digits.");
            return false;
        }
        socket = new PacketPeerUdp();
        if (socket.ConnectToHost(address, PORT) != Error.Ok)
        {
            stop("Can't reach that network.");
            return false;
        }
        invite = code;
        mine = profile;
        Array.Resize(ref secret, 4);
        BinaryPrimitives.WriteUInt32LittleEndian(secret.AsSpan(0), (uint)StringExtensions.ToInt(code[^6..]));
        ticket = new Crypto().GenerateRandomBytes(16);
        last_heard = (int)(long)Time.GetTicksMsec();
        phase = "connecting";
        return true;
    }

    public virtual bool can_send_soil()
    {
        return socket != null;
    }

    public void send(int kind) => send(kind, Array.Empty<byte>());
    public virtual void send(int kind, byte[] payload)
    {
        byte[] data = new byte[4 + ticket.Length + payload.Length];
        data[0] = 83;
        data[1] = 67;
        data[2] = VERSION;
        data[3] = (byte)kind;
        ticket.CopyTo(data, 4);
        payload.CopyTo(data, 4 + ticket.Length);
        socket.PutPacket(data);
    }

    public virtual void approve()
    {
        if (phase == "approve")
        {
            phase = "riding";
            retry = 0;
            last_heard = (int)(long)Time.GetTicksMsec();
            send(START, world.Concat(mine).Concat(revisions()).ToArray());
        }
    }

    public void stop() => stop("");
    public virtual void stop(string why)
    {
        if (socket != null)
        {
            if (phase is "riding" or "approve" or "starting")
            {
                send(LEAVE);
            }
            socket.Close();
            socket = null;
        }
        phase = "";
        reason = why;
    }

    public void _receive(byte[] data, int now)
    {
        if (data.Length < HEADER || data.Length > MTU)
        {
            return;
        }
        if (data[0] != 83 || data[1] != 67)
        {
            return;
        }
        if (data[2] != VERSION)
        {
            if ((phase is "connecting" or "starting") && data[4..HEADER].SequenceEqual(ticket))
            {
                stop("Version mismatch. Update both games.");
            }
            return;
        }
        byte kind = data[3];
        byte[] payload = data[HEADER..];
        if (phase == "hosting")
        {
            if (kind != HELLO || payload.Length != 22)
            {
                return;
            }
            string sender = socket.GetPacketIP();
            if (scope(sender) != scope(unpack(invite)))
            {
                return;
            }
            if (!payload[0..4].SequenceEqual(secret))
            {
                attempts += 1;
                if (attempts >= 12)
                {
                    stop("Too many incorrect codes. Create a new ride.");
                }
                return;
            }
            if (!valid_ride(payload[4..14]))
            {
                return;
            }
            address = sender;
            port = socket.GetPacketPort();
            if (socket.ConnectToHost(address, port) != Error.Ok)
            {
                stop("Guest connection failed.");
                return;
            }
            ticket = data[4..HEADER];
            if (!payload.AsSpan(14).SequenceEqual(revisions()))
            {
                send(BUILD, revisions());
                stop(Incompatible);
                return;
            }
            theirs = payload[4..14];
            last_heard = now;
            phase = "approve";
            send(WAIT);
            return;
        }
        if (!data[4..HEADER].SequenceEqual(ticket) || socket.GetPacketIP() != address || socket.GetPacketPort() != port)
        {
            return;
        }
        _handle(kind, payload, now);
    }

    public void _handle(int kind, byte[] payload, int now)
    {
        if (kind == HELLO)
        {
            if (hosting && (phase is "approve" or "riding") && payload.SequenceEqual(secret.Concat(theirs).Concat(revisions()).ToArray()))
            {
                send(phase == "approve" ? WAIT : START, phase == "approve" ? Array.Empty<byte>() : world.Concat(mine).Concat(revisions()).ToArray());
                last_heard = now;
            }
        }
        else if (kind == WAIT)
        {
            if (!hosting && (phase is "connecting" or "starting"))
            {
                phase = "starting";
                last_heard = now;
            }
        }
        else if (kind == START)
        {
            if (hosting || !(phase is "connecting" or "starting") || payload.Length != 24)
            {
                return;
            }
            if (!payload.AsSpan(16).SequenceEqual(revisions()))
            {
                stop(Incompatible);
                return;
            }
            if (!valid_world(payload[0..6]) || !valid_ride(payload[6..16]))
            {
                return;
            }
            world = payload[0..6];
            theirs = payload[6..16];
            phase = "riding";
            last_heard = now;
            retry = 0;
        }
        else if (kind == FRAME || kind == IDLE)
        {
            if (phase != "riding" || payload.Length < 15)
            {
                return;
            }
            uint number = BinaryPrimitives.ReadUInt32LittleEndian(payload.AsSpan(0));
            if (number <= received) return;
            byte[] kit = payload[4..14];
            if (!valid_ride(kit)) return;
            byte[] body = payload[14..];
            if (hosting ? !RideCodec.ValidControls(body, RideState.ACTIONS.Count) : AcceptSnapshot?.Invoke(kit, body) != true)
                return;
            received = number;
            last_heard = now;
            theirs = kit;
            frame = body;
            paused = kind == IDLE;
        }
        else if (kind == BUILD)
        {
            if (phase is "connecting" or "starting") stop(Incompatible);
        }
        else if (kind == SOIL)
        {
            if (phase == "riding" && !hosting && payload.Length > 4)
            {
                if (!soil.receive((int)BinaryPrimitives.ReadUInt32LittleEndian(payload.AsSpan(0)), payload[4..]))
                {
                    stop("Terrain sync interrupted. Create a new ride.");
                }
            }
        }
        else if (kind == LEAVE)
        {
            stop("Rider left the session.");
        }
    }

    public virtual void poll()
    {
        if (socket == null)
        {
            return;
        }
        long now = (long)Time.GetTicksMsec();
        // Limit per-frame work and coalesce old poses on a busy connection.
        for (int i = 0, available = Math.Min(socket.GetAvailablePacketCount(), 48); i < available; i++)
        {
            byte[] packet = socket.GetPacket();
            if (socket.GetPacketError() == Error.Ok)
            {
                _receive(packet, (int)now);
            }
            if (socket == null)
            {
                return;
            }
        }
        if (now - last_heard > (phase == "hosting" ? 300000 : 15000))
        {
            stop(phase == "hosting" ? "Invite expired." : "No reply. Check the code, network and game versions.");
        }
        else if ((phase is "connecting" or "starting") && now >= retry)
        {
            send(HELLO, secret.Concat(mine).Concat(revisions()).ToArray());
            retry = (int)(now + 500);
        }
    }

    public void transmit(byte[] pose, bool idle)
    {
        byte[] packet = new byte[4 + mine.Length + pose.Length];
        sent += 1;
        BinaryPrimitives.WriteUInt32LittleEndian(packet.AsSpan(0), sent);
        // Repeat the loadout so a dropped swap packet cannot strand a LAN guest.
        mine.CopyTo(packet, 4);
        pose.CopyTo(packet, 4 + mine.Length);
        send(idle ? IDLE : FRAME, packet);
    }
}
