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

    // A compatible development relay can exercise the upcoming flooded room.
    // The shipped game and the current public relay share the dry district.
    internal static bool SupportsWash(string url)
    {
#if DEBUG
        return OS.GetEnvironment("SLIPCREST_TEST_WASH") == "1" &&
            Uri.TryCreate(url, UriKind.Absolute, out var uri) && uri.Scheme == "ws" && uri.IsLoopback;
#else
        return false;
#endif
    }
    internal override bool WashSupported => SupportsWash(endpoint);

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

    public void send_frame(byte[] data)
    {
        if (ws != null && ws.GetReadyState() == WebSocketPeer.State.Open && ws.GetCurrentOutboundBufferedAmount() < 24576)
        {
            if (!recovering && ws.PutPacket(data) != Error.Ok && !interrupt())
            {
                stop("Ride connection interrupted.");
            }
        }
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

    public void _notice(string text)
    {
        Variant data = Json.ParseString(text);
        if (!(data.VariantType == Variant.Type.Dictionary))
        {
            return;
        }
        if (data.AsGodotDictionary().ContainsKey("rides") && phase == "browse")
        {
            directory = data.AsGodotDictionary()["rides"].AsGodotArray();
            arrived = true;
        }
        else if (data.AsGodotDictionary().ContainsKey("you") && (you == 0 || (recovering && phase == "connecting")))
        {
            byte[] raw = Convert.FromHexString(data.AsGodotDictionary()["world"].AsString());
            if (!Accepts(raw))
            {
                stop("Incompatible ride settings.");
                return;
            }
            if (recovering && (data.AsGodotDictionary()["code"].AsString() != invite || !raw.SequenceEqual(world) || data.AsGodotDictionary()["name"].AsString() != title))
            {
                stop("The original room has closed.");
                return;
            }
            world = raw;
            you = data.AsGodotDictionary()["you"].AsInt32();
            invite = data.AsGodotDictionary()["code"].AsString();
            title = data.AsGodotDictionary()["name"].AsString();
            listed = data.AsGodotDictionary()["public"].AsBool();
        }
        else if (data.AsGodotDictionary().ContainsKey("roster") && you != 0)
        {
            GDict members = new GDict();
            foreach (Variant rowValue in data.AsGodotDictionary()["roster"].AsGodotArray())
            {
                GArray row = rowValue.AsGodotArray();
                members[row[0].AsInt32()] = row[1].AsInt32();
            }
            if (!members.ContainsKey(you) || members.Count > CAP)
            {
                stop("Ride closed.");
                return;
            }
            seats = members;
            if (recovering)
            {
                rejoined = true;
                recovering = false;
                retries = 0;
            }
            phase = "riding";
        }
        else if (data.AsGodotDictionary().ContainsKey("strap") && you != 0)
        {
            incoming.Add(new Vector2I(data.AsGodotDictionary()["strap"].AsGodotArray()[0].AsInt32(), data.AsGodotDictionary()["strap"].AsGodotArray()[1].AsInt32()));
        }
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
