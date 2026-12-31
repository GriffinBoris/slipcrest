#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;

namespace Slipcrest.Runtime;

public partial class RoomLink : FriendLink
{
    // The relay owns admission, rider IDs and disconnects. Each client drives
    // its own vehicle. No single connection must stay alive to keep a ride open.
    public const string ENDPOINT = RelayLink.ENDPOINT;
    public const string GAME = "slipcrest-2";
    public const int CAP = 10;
    public WebSocketPeer ws;
    public string endpoint = ENDPOINT;

    public string request = "";
    public int you = 0;
    public string title = "";
    public bool listed = false;
    public GDict seats = new GDict();
    public GArray directory = new GArray();
    public GArray incoming = new GArray();
    public bool arrived = false;
    public int retry_at = 0;
    public int retries = 0;
    public bool recovering = false;
    public bool rejoined = false;

    public bool interrupt()
    {
        if (you == 0 || string.IsNullOrEmpty(invite) || retries >= 3)
        {
            return false;
        }
        CloseSocket();
        incoming.Clear();
        recovering = true;
        phase = "retry";
        retry_at = (int)((long)Time.GetTicksMsec() + 650 * (1 << retries));
        retries += 1;
        return true;
    }

    // Release the native socket while the networking backend is still live.
    // Waiting for a finalizer is unreliable during a simultaneous room exit.
    private void CloseSocket()
    {
        if (ws == null) return;
        ws.Close(-1);
        ws.Dispose();
        ws = null;
    }

    public void connect_room(string opening)
    {
        request = opening;
        hosting = true;
        phase = opening.StartsWith("RIDE") ? "opening" : "connecting";
        if (opening.StartsWith("FIND"))
        {
            phase = "browse";
        }
        CloseSocket();
        ws = new WebSocketPeer();
        ws.InboundBufferSize = 1048576;
        ws.OutboundBufferSize = 65536;
        ws.MaxQueuedPackets = 1024;
        last_heard = (int)(long)Time.GetTicksMsec();
        if (ws.ConnectToUrl(endpoint) != Error.Ok && !interrupt())
        {
            stop("Could not contact the ride server.");
        }
    }

    public void enter(string code)
    {
        phase = "connecting";
        last_heard = (int)(long)Time.GetTicksMsec();
        send_text("ENTER " + GAME + " " + code);
    }

    public void send_text(string message)
    {
        if (recovering && ws == null)
        {
            return;
        }
        if ((ws == null || ws.SendText(message) != Error.Ok) && !interrupt())
        {
            stop("Ride connection interrupted.");
        }
    }

    public bool send_frame(byte[] data)
    {
        if (recovering || ws == null || ws.GetReadyState() != WebSocketPeer.State.Open ||
            ws.GetCurrentOutboundBufferedAmount() >= 24576) return false;
        if (ws.PutPacket(data) == Error.Ok) return true;
        if (!interrupt()) stop("Ride connection interrupted.");
        return false;
    }

    public override void stop(string why)
    {
        recovering = false;
        retry_at = 0;
        CloseSocket();
        phase = "";
        reason = why;
        incoming.Clear();
    }

    private static bool Number(Variant value, int min, int max)
    {
        if (value.VariantType is not (Variant.Type.Int or Variant.Type.Float)) return false;
        double n = value.AsDouble();
        return n >= min && n <= max && n == Math.Truncate(n);
    }

    private static bool Code(Variant value) => value.VariantType == Variant.Type.String &&
        value.AsString() is { Length: 4 } code && code.All(char.IsAsciiDigit);

    private static bool Title(Variant value) => value.VariantType == Variant.Type.String &&
        value.AsString() is { Length: > 0 and <= 64 } name && !name.Any(char.IsControl);

    private static bool Pair(Variant value, int min, int max, out Vector2I pair)
    {
        pair = default;
        if (value.VariantType != Variant.Type.Array) return false;
        var row = value.AsGodotArray();
        if (row.Count != 2 || !Number(row[0], 1, ushort.MaxValue) || !Number(row[1], min, max)) return false;
        pair = new(row[0].AsInt32(), row[1].AsInt32());
        return true;
    }

    public void _notice(string text)
    {
        using var json = new Json();
        if (json.Parse(text) != Error.Ok || json.Data.VariantType != Variant.Type.Dictionary ||
            !Notice(json.Data.AsGodotDictionary())) stop("Invalid ride details. Please reconnect.");
    }

    private bool Notice(GDict data)
    {
        if (data.TryGetValue("rides", out var rides) && phase == "browse")
        {
            if (rides.VariantType != Variant.Type.Array) return false;
            var rows = rides.AsGodotArray();
            if (rows.Count > 10000) return false;
            foreach (Variant item in rows)
            {
                if (item.VariantType != Variant.Type.Array) return false;
                var row = item.AsGodotArray();
                if (row.Count != 3 || !Code(row[0]) || !Title(row[1]) || !Number(row[2], 0, CAP)) return false;
            }
            directory = rows;
            arrived = true;
        }
        else if (data.TryGetValue("you", out var id) && (you == 0 || recovering && phase == "connecting"))
        {
            if (!Number(id, 1, ushort.MaxValue) || !data.TryGetValue("world", out var settings) ||
                settings.VariantType != Variant.Type.String || settings.AsString() is not { Length: 12 } hex ||
                !hex.All(char.IsAsciiHexDigit) || !data.TryGetValue("code", out var code) || !Code(code) ||
                !data.TryGetValue("name", out var name) || !Title(name) ||
                !data.TryGetValue("public", out var visible) || visible.VariantType != Variant.Type.Bool) return false;
            byte[] raw = Convert.FromHexString(hex);
            if (!valid_world(raw)) return false;
            if (recovering && (code.AsString() != invite || !raw.SequenceEqual(world) || name.AsString() != title))
            {
                stop("The original room has closed.");
                return true;
            }
            world = raw;
            you = id.AsInt32();
            invite = code.AsString();
            title = name.AsString();
            listed = visible.AsBool();
        }
        else if (data.TryGetValue("roster", out var roster) && you != 0)
        {
            if (roster.VariantType != Variant.Type.Array || roster.AsGodotArray().Count > CAP) return false;
            var members = new GDict();
            int occupied = 0;
            foreach (Variant item in roster.AsGodotArray())
            {
                if (!Pair(item, 0, CAP - 1, out var seat) || members.ContainsKey(seat.X) ||
                    (occupied & (1 << seat.Y)) != 0) return false;
                occupied |= 1 << seat.Y;
                members[seat.X] = seat.Y;
            }
            if (!members.ContainsKey(you)) return false;
            seats = members;
            if (recovering)
            {
                rejoined = true;
                recovering = false;
                retries = 0;
            }
            phase = "riding";
        }
        else if (data.TryGetValue("strap", out var strap) && you != 0)
        {
            if (!Pair(strap, 0, ushort.MaxValue, out var ends) || ends.X == ends.Y) return false;
            incoming.Add(ends);
        }
        // Anything else is late. The list still refreshes while a rider enters from it.
        return true;
    }

    public override void poll()
    {
        if (phase == "retry" && (long)Time.GetTicksMsec() >= retry_at)
        {
            connect_room(string.Format(CultureInfo.InvariantCulture, "ENTER {0} {1}", GAME, invite));
        }
        if (ws == null)
        {
            return;
        }
        ws.Poll();
        if (ws.GetReadyState() == WebSocketPeer.State.Closed)
        {
            if (ws.GetCloseCode() < 4000 && (recovering || phase == "riding") && interrupt())
            {
                return;
            }
            string why = new GDict
            {
                [4001] = "Ride not found. Check the code.",
                [4002] = "Session expired. Please reconnect.",
                [4004] = "Server busy. Try again in a moment.",
                [4005] = "This ride needs a compatible game version.",
                [4006] = "Ride full. Choose another ride."
            }.GetValueOrDefault(ws.GetCloseCode(), "Disconnected. Rejoin with the ride code.").AsString();
            stop(why);
            return;
        }
        if (phase != "riding" && (long)Time.GetTicksMsec() - last_heard > 16000)
        {
            if (!interrupt())
            {
                stop("Ride server did not respond.");
            }
            return;
        }
        if (ws.GetReadyState() != WebSocketPeer.State.Open)
        {
            return;
        }
        if (!string.IsNullOrEmpty(request))
        {
            ws.SetNoDelay(true);
            send_text(request);
            request = "";
            return;
        }
        for (int _i = 0, available = Math.Min(96, ws.GetAvailablePacketCount()); _i < available; _i++)
        {
            byte[] packet = ws.GetPacket();
            last_heard = (int)(long)Time.GetTicksMsec();
            if (ws.WasStringPacket())
            {
                _notice(System.Text.Encoding.UTF8.GetString(packet));
                if (ws == null)
                {
                    return;
                }
            }
            else if (phase == "riding" && packet.Length >= 318 && packet.Length <= 942)
            {
                incoming.Add(packet);
            }
        }
    }
}
