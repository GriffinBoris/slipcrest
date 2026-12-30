#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;

namespace Slipcrest.Runtime;

public partial class RelayLink : FriendLink
{
    // Only lobby control uses text. Peers exchange bounded binary game packets
    // after the relay has paired them and the host has confirmed the request.
    public const string ENDPOINT = "wss://home.griffinboris.com/game-relay/v1";
    public const string GAME = "slipcrest-1";
    public static readonly GDict DEADLINES = new GDict
    {
        ["opening"] = 12000,
        ["connecting"] = 12000,
        ["hosting"] = 300000,
        ["approve"] = 60000,
        ["starting"] = 60000,
        ["syncing"] = 15000,
        ["riding"] = 15000
    };
    public static readonly GDict ERRORS = new GDict
    {
        [4000] = "The other rider left or declined the request.",
        [4001] = "Invite unavailable. Check the code or ask for a new one.",
        [4002] = "Invite or connection timed out. Try a new ride.",
        [4004] = "Relay busy. Wait a minute and try again.",
        [4005] = "Update both copies of Slipcrest and try again."
    };
    public WebSocketPeer ws;
    public bool requested = false;
    public string endpoint = ENDPOINT;
    public TlsOptions tls;

    public override bool host(string _ip, byte[] profile, int zone, int sky)
    {
        if (!prepare_world(profile, zone, sky))
        {
            stop("Invalid ride settings.");
            return false;
        }
        hosting = true;
        return _connect(profile);
    }

    public override bool join(string code, byte[] profile)
    {
        if (code.Length != 8 || !code.IsValidInt() || new GArray { "+", "-" }.Contains(code.Left(1)) || !FriendLink.valid_ride(profile))
        {
            stop("Check all eight digits.");
            return false;
        }
        invite = code;
        return _connect(profile);
    }

    public bool _connect(byte[] profile)
    {
        mine = profile;
        ws = new WebSocketPeer();
        ws.InboundBufferSize = 131072;
        ws.OutboundBufferSize = 16384;
        ws.MaxQueuedPackets = 96;
        if (ws.ConnectToUrl(endpoint, tls) != Error.Ok)
        {
            stop("Can't contact the ride server. Check your connection.");
            return false;
        }
        phase = hosting ? "opening" : "connecting";
        last_heard = (int)(long)Time.GetTicksMsec();
        return true;
    }

    public void _control(string text)
    {
        if (ws.SendText(text) != Error.Ok)
        {
            stop("Connection lost. Please try again.");
        }
    }

    public override void approve()
    {
        if (phase == "approve")
        {
            phase = "syncing";
            last_heard = (int)(long)Time.GetTicksMsec();
            _control("ACCEPT " + address);
        }
    }

    public void _notice(string text)
    {
        string value = text.Split(" ").ElementAtOrDefault(1) ?? "";
        bool numeric = value.IsValidInt() && !new GArray { "+", "-" }.Contains(value.Left(1));
        if (phase == "opening" && text == "CODE " + value && numeric && value.Length == 8)
        {
            invite = value;
            phase = "hosting";
        }
        else if (phase == "hosting" && text == "REQUEST " + value && numeric && value.Length == 4)
        {
            address = value;
            phase = "approve";
        }
        else if (phase == "connecting" && text == "WAIT " + value && numeric && value.Length == 4)
        {
            address = value;
            phase = "starting";
        }
        else if (text == "READY" && (phase is "starting" or "syncing"))
        {
            phase = "syncing";
            if (hosting)
            {
                send(FriendLink.START, world.Concat(mine).Concat(revisions()).ToArray());
            }
            else
            {
                send(FriendLink.HELLO, mine.Concat(revisions()).ToArray());
            }
        }
        else
        {
            stop("Unexpected reply. Update both games and retry.");
        }
        last_heard = (int)(long)Time.GetTicksMsec();
    }

    public void _binary(byte[] data)
    {
        if (data.Length < 4 || data.Length > FriendLink.MTU || data[0] != 83 || data[1] != 67)
        {
            return;
        }
        if (data[2] != FriendLink.VERSION)
        {
            if (phase == "syncing")
            {
                stop("Version mismatch. Update both games.");
            }
            return;
        }
        byte kind = data[3];
        byte[] payload = data[4..];
        if (phase == "syncing")
        {
            if (hosting && kind == FriendLink.HELLO)
            {
                if (payload.Length != 18 || !payload.AsSpan(10).SequenceEqual(revisions()) || !valid_ride(payload[..10]))
                {
                    stop(Incompatible);
                    return;
                }
                peer_release = release;
                theirs = payload[..10];
                phase = "riding";
                last_heard = (int)(long)Time.GetTicksMsec();
            }
            else if (!hosting && kind == FriendLink.START)
            {
                phase = "starting";
                _handle(kind, payload, (int)(long)Time.GetTicksMsec());
                if (phase != "riding")
                {
                    stop(Incompatible);
                }
            }
        }
        else if (phase == "riding" && new GArray { FriendLink.FRAME, FriendLink.IDLE, FriendLink.LEAVE, FriendLink.SOIL, FriendLink.BUILD }.Contains(kind))
        {
            _handle(kind, payload, (int)(long)Time.GetTicksMsec());
        }
    }

    public override bool can_send_soil()
    {
        return ws != null && ws.GetReadyState() == WebSocketPeer.State.Open && ws.GetCurrentOutboundBufferedAmount() < 12000;
    }

    public override void send(int kind, byte[] payload)
    {
        if (ws == null || ws.GetReadyState() != WebSocketPeer.State.Open)
        {
            return;
        }
        // Drop stale snapshots locally if the uplink stalls.
        if (new GArray { FriendLink.FRAME, FriendLink.IDLE }.Contains(kind) && ws.GetCurrentOutboundBufferedAmount() > 2048)
        {
            return;
        }
        if (ws.PutPacket(new byte[] { 83, 67, (byte)FriendLink.VERSION, (byte)kind }.Concat(payload).ToArray()) != Error.Ok)
        {
            stop("Ride connection interrupted.");
        }
    }

    public override void poll()
    {
        if (ws == null)
        {
            return;
        }
        ws.Poll();
        WebSocketPeer.State state = ws.GetReadyState();
        if (state == WebSocketPeer.State.Closed)
        {
            string fallback = phase == "riding" ? "Connection lost." : "Can't reach the ride server. Try again later or use LAN.";
            stop(ERRORS.GetValueOrDefault(ws.GetCloseCode(), fallback).AsString());
            return;
        }
        if ((long)Time.GetTicksMsec() - last_heard > DEADLINES[phase].AsInt32())
        {
            stop(phase == "syncing" ? "Ride timed out. Update both games." : "Ride timed out. Create a new invite.");
            return;
        }
        if (state != WebSocketPeer.State.Open)
        {
            return;
        }
        if (!requested)
        {
            requested = true;
            ws.SetNoDelay(true);
            _control(hosting ? "HOST " + GAME : "JOIN " + GAME + " " + invite);
            return;
        }
        for (int i = 0, available = Math.Min(48, ws.GetAvailablePacketCount()); i < available; i++)
        {
            byte[] packet = ws.GetPacket();
            if (ws.WasStringPacket())
            {
                _notice(System.Text.Encoding.ASCII.GetString(packet));
            }
            else
            {
                _binary(packet);
            }
            if (ws == null)
            {
                return;
            }
        }
    }

    public override void stop(string why)
    {
        if (ws != null)
        {
            ws.Close();
            ws = null;
        }
        phase = "";
        reason = why;
    }
}
