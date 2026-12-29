#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using System.Globalization;

namespace Slipcrest.Runtime;

public partial class FriendLobby : RefCounted
{
    public const string INTERNET = "Internet";
    public const string DIRECT = "Private pair";
    public const double WIDTH = 726.0;
    public GArray addresses = new GArray();
    public int address_index = 0;
    public string code = "";
    public string state = "choose";
    public string message = "";
    public int choice = 0;
    public bool has_camp = false;
    public bool dry_launch { get; private set; }
    public bool coastal_launch => CoastDrops.Contains(zone);
    public int zone { get; private set; }
    private bool _wash;
    private bool _pairCoast, _pairWash;

    internal void ChooseStart(int site, bool wash)
    {
        _wash = wash;
        _pairCoast = CoastDrops.Contains(site);
        _pairWash = site == Parks.WashDrop;
        dry_launch = _pairWash && !wash;
        zone = dry_launch || site == RideGame.MARKED ? 0 : site;
    }

    public int cursor = 0;
    public string _draft = string.Concat(Enumerable.Repeat(" ", 16));
    public bool _pad = false;
    public GArray rides = new GArray();
    public string selected_code = "";
    public bool loaded = false;

    public void refresh(GArray rows, bool received)
    {
        rides = rows;
        loaded = received;
        if (string.IsNullOrEmpty(selected_code) && rides.Count != 0)
        {
            selected_code = rides[0].AsGodotArray()[0].AsString();
        }
    }

    public void move_room(int direction)
    {
        if (rides.Count == 0)
        {
            return;
        }
        int pos = Array.IndexOf(rides.Select(row => row.AsGodotArray()[0].AsString()).ToArray(), selected_code);
        selected_code = rides[Mathf.PosMod(pos + direction, rides.Count)].AsGodotArray()[0].AsString();
        message = "";
    }

    private string SelectedAddress => addresses.Count == 0
        ? string.Empty
        : addresses[Mathf.PosMod(address_index, addresses.Count)].AsString();

    public bool online() => SelectedAddress is INTERNET or DIRECT;

    public bool group() => SelectedAddress == INTERNET;

    public bool preview() => state == "choose" && choice is -1 or 0 or 3 && group();

    public int length() => SelectedAddress switch
    {
        INTERNET => 4,
        DIRECT => 8,
        _ => 16
    };

    public void digit(int n)
    {
        if (state != "entry" || n < 0 || n > 9)
        {
            return;
        }
        _draft = _draft.Remove(cursor, 1).Insert(cursor, n.ToString());
        cursor = Math.Min(length() - 1, cursor + 1);
        _pad = false;
        message = "";
    }

    public string press(string cmd)
    {
        bool back = cmd == "back" || cmd == "pause";
        if (state == "choose")
        {
            if (back)
            {
                return "cancel";
            }
            if (cmd is "up" or "down")
            {
                int step = cmd == "down" ? 1 : -1;
                // The drop row sits just above Create. Keep the two join
                // actions in the same order on every network.
                choice = group() ? Mathf.PosMod(choice + 1 + step, has_camp ? 6 : 5) - 1
                    : Mathf.PosMod(choice + step, 2);
                message = "";
            }
            else if (group() && (cmd is "prev_tab" or "next_tab" || (choice == -1 && cmd is "left" or "right")))
            {
                zone = CoastDrops.Next(zone, cmd is "next_tab" or "right" ? 1 : -1, false, _wash);
                dry_launch = false;
                message = "";
            }
            else if ((cmd is "left" or "right") && choice < 2 && (choice == 0 || addresses.Contains(INTERNET)) && addresses.Count > 1)
            {
                int delta = cmd == "right" ? 1 : -1;
                address_index = Mathf.PosMod(address_index + delta, addresses.Count);
                message = "";
            }
            else if (cmd == "ok")
            {
                message = "";
                if (choice == -1)
                {
                    choice = 0;
                    return "";
                }
                if (choice == 0)
                {
                    if (addresses.Count == 0)
                    {
                        message = "Connect to Wi-Fi or Tailscale, then reopen this menu.";
                        return "";
                    }
                    address_index = Mathf.PosMod(address_index, addresses.Count);
                    return "host";
                }
                if (group() && choice == 2)
                {
                    rides.Clear();
                    loaded = false;
                    selected_code = "";
                    return "browse";
                }
                if (group() && choice == 4 && has_camp)
                {
                    return "camp";
                }
                if (group() && choice == 3)
                {
                    return "public";
                }
                state = "entry";
                cursor = 0;
                code = "";
                _draft = string.Concat(Enumerable.Repeat(" ", length()));
                _pad = false;
            }
        }
        else if (state == "entry")
        {
            if (back)
            {
                state = "choose";
                choice = 1;
                message = "";
            }
            else if (cmd is "left" or "right")
            {
                // Moving past a zero on the pad commits it without requiring
                // a separate button for each digit of the address and PIN.
                if (_draft[cursor].ToString() == " ")
                {
                    _draft = _draft.Remove(cursor, 1).Insert(cursor, "0");
                }
                cursor = Mathf.PosMod(cursor + (cmd == "right" ? 1 : -1), length());
                _pad = true;
                message = "";
            }
            else if (cmd is "up" or "down")
            {
                int n = _draft[cursor].ToString() != " " ? StringExtensions.ToInt(_draft[cursor].ToString()) : 0;
                _draft = _draft.Remove(cursor, 1).Insert(cursor, Mathf.PosMod(n + (cmd == "up" ? 1 : -1), 10).ToString());
                _pad = true;
                message = "";
            }
            else if (cmd == "ok")
            {
                if (_pad && _draft[cursor].ToString() == " ")
                {
                    _draft = _draft.Remove(cursor, 1).Insert(cursor, "0");
                }
                int gap = _draft.IndexOf(" ");
                if (gap >= 0)
                {
                    message = string.Format(CultureInfo.InvariantCulture, "Finish all {0} digits to join.", length());
                    cursor = gap;
                    return "";
                }
                code = _draft;
                message = "";
                return "join";
            }
        }
        else if (state == "browse")
        {
            if (back)
            {
                return "stop";
            }
            if (cmd is "up" or "down")
            {
                move_room(cmd == "down" ? 1 : -1);
            }
            else if (cmd == "ok")
            {
                foreach (Variant rowValue in rides)
                {
                    GArray row = rowValue.AsGodotArray();
                    if (row[0].AsString() == selected_code)
                    {
                        if (row[2].AsInt32() >= 10)
                        {
                            message = "Ride full. Pick another.";
                            return "";
                        }
                        code = selected_code;
                        return "join";
                    }
                }
                message = "Choose an available ride.";
            }
        }
        else if (state == "approve")
        {
            if (cmd == "ok")
            {
                return "accept";
            }
            if (back)
            {
                return "decline";
            }
        }
        else if (state == "opening" || state == "hosting" || state == "connecting" || state == "starting" || state == "syncing")
        {
            if (back)
            {
                return "stop";
            }
        }
        return "";
    }

    public string _network()
    {
        if (online())
        {
            return DIRECT;
        }
        if (addresses.Count == 0)
        {
            return "No local address";
        }
        string ip = addresses[Mathf.PosMod(address_index, addresses.Count)].AsString();
        string label = FriendLink.scope(ip) == "mesh" ? "Tailscale" : "LAN";
        return label + "   /   " + ip;
    }

    public void _options(Node2D ui, double x, double y)
    {
        for (int row = 0; row < 2; row++)
        {
            double top = y + 87.0 * row;
            bool active = row == choice;
            if (active)
            {
                ui.Call("slash", x - 18.0, top, WIDTH + 10.0, 76.0, ui.Get("ORANGE").AsColor(), 16.0);
                ui.Call("slash", x + WIDTH - 2.0, top, 27.0, 76.0, ui.Get("ORANGE").AsColor(), 16.0);
            }
            else
            {
                ui.Call("box", x, top + 76.0, WIDTH, 1.0, new Color("ffffff40"));
            }
            string label = row == 0 ? "CREATE RIDE" : "JOIN WITH CODE";
            ui.Call("txt", new Vector2((float)(x + (active ? 21.0 : 6.0)), (float)(top + 51.0)), label, 38, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
            string value = row == 0 ? _network() : string.Format(CultureInfo.InvariantCulture, "{0} digits", length());
            if (addresses.Count > 1 && active)
            {
                value = "‹    " + value + "    ›";
            }
            ui.Call("txt", new Vector2((float)(x + WIDTH - 37.0), (float)(top + 46.0)), value, 24, ui.Get("PAPER").AsColor(), ui.Get("body").As<Font>(), 2);
        }
    }

    public void _numbers(Node2D ui, double x, double y)
    {
        bool entry = state == "entry";
        string digits = entry ? _draft : code;
        Color accent = state == "hosting" ? ui.Get("ORANGE").AsColor() : ui.Get("CYAN").AsColor();
        double pitch = group() ? 126.0 : (online() ? 84.0 : 40.0);
        double width = pitch * 4.0 + 2.0;
        for (int block = 0; block < (length() / 4); block++)
        {
            double left = x + block * (width + 26.0);
            ui.Call("box", left, y, width, 87.0, new Color("071019c9"));
            ui.Call("box", left, y + 87.0, width, 3.0, !entry ? accent : new Color("ffffff4d"));
            for (int column = 0; column < 4; column++)
            {
                int index = 4 * block + column;
                string value = index < digits.Length ? digits[index].ToString() : " ";
                double center = left + 1.0 + (column + .5) * pitch;
                Color ink = ui.Get("PAPER").AsColor();
                if (entry && index == cursor)
                {
                    ui.Call("box", center - pitch * .5, y - 3.0, pitch, 96.0, ui.Get("CYAN").AsColor());
                    ink = ui.Get("INK").AsColor();
                    if (value == " ")
                    {
                        // A partial keyboard entry still needs an explicit zero.
                        value = _pad || string.IsNullOrEmpty(_draft.Trim()) ? "0" : "–";
                    }
                }
                else if (value == " ")
                {
                    value = "–";
                    ink = ui.Get("DIM").AsColor();
                }
                ui.Call("txt", new Vector2((float)center, (float)(y + 63.0)), value, 52, ink, ui.Get("body").As<Font>(), 1);
            }
        }
    }

    public void draw(Node2D ui, Vector2 size)
    {
        double x = 90.0 + (size.X - 1600.0) * .12;
        double y = (size.Y - 900.0) * .5;
        double edge = x + WIDTH;
        ui.Call("gradient", 0, 0, edge, size.Y, new Color("091019fc"), new Color("091019df"));
        ui.Call("gradient", edge, 0, 366.0, size.Y, new Color("091019df"), new Color("09101900"));
        ui.Call("gradient", 0, size.Y - 238.0, size.X, 238.0, new Color("060c1300"), new Color("060c13eb"), false);
        if (group() && !(state is "approve" or "starting" or "hosting"))
        {
            _online(ui, x, y);
            if (preview() && ui.Get("game").As<RideGame>() is RideGame host)
            {
                ui.Call("txt", new Vector2(size.X - 80, size.Y - 91), RideGame.PlaceName(zone).ToUpperInvariant(),
                    38, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>(), 2, 4);
                ui.Call("txt", new Vector2(size.X - 80, size.Y - 54), RideGame.RIDES[host.selection[0].AsInt32()],
                    22, ui.Get("CYAN").AsColor(), ui.Get("body").As<Font>(), 2, 3);
            }
            return;
        }
        ui.Call("mark", x, y + 69.0, 1.08);
        ui.Call("txt", new Vector2((float)(x + 89.0), (float)(y + 93.0)), "SLIPCREST     /     FREE RIDE ONLY", 22);
        string title = online() ? "PRIVATE PAIR" : "LOCAL RIDE";
        string line = "Internet   /   Play from different homes with a private code.";
        if (!online())
        {
            line = "Private network   /   Use the same Wi-Fi or Tailscale.";
        }
        string note = "";
        string hint = "";
        if (state == "choose")
        {
            _options(ui, x, y + 312.0);
            if (choice == 0)
            {
                note = online() ? "Host with your drop zone, weather and dune seed." : "Choose the network you and your friend share.";
                if (addresses.Count <= 1)
                {
                    note = "Host with the drop zone and weather you chose in the garage.";
                }
                if (_pairCoast) note = "Coastal rooms start at Razorback. Ride north to the sea.";
                if (_pairWash) note = "Heron Wash is local. Hosting starts in Launch Valley.";
                hint = "↑ ↓   Select      ";
                if (addresses.Count > 1)
                {
                    hint += "‹ ›   Network      ";
                }
                hint += "A / Enter   Create      B / Esc   Garage";
            }
            else
            {
                note = online() ? "Ask for the eight-digit invite." : "Ask for the 16-digit network code.";
                hint = "↑ ↓   Select      ‹ ›   Network      A / Enter   Enter code      B / Esc   Garage";
            }
        }
        else if ((state == "starting") && online())
        {
            title = "WAITING FOR HOST";
            line = "Read this number to your friend before they accept.";
            ui.Call("txt", new Vector2((float)x, (float)(y + 332.0)), "MATCH NUMBER", 27, ui.Get("CYAN").AsColor(), ui.Get("DISPLAY").As<Font>());
            ui.Call("txt", new Vector2((float)x, (float)(y + 428.0)), message, 82);
            note = "If the numbers differ, cancel and ask for a new invite.";
            hint = "B / Esc   Cancel";
        }
        else if (state == "approve")
        {
            title = "RIDER REQUEST";
            line = "Check the address with your friend before accepting.";
            if (online())
            {
                line = "Check this number with your friend before accepting.";
            }
            ui.Call("txt", new Vector2((float)x, (float)(y + 332.0)), online() ? "MATCH NUMBER" : "GUEST ADDRESS", 27, ui.Get("CYAN").AsColor(), ui.Get("DISPLAY").As<Font>());
            ui.Call("txt", new Vector2((float)x, (float)(y + 406.0)), message, 52);
            ui.Call("slash", x - 13.0, y + 445.0, 338.0, 74.0, ui.Get("ORANGE").AsColor(), 16.0);
            ui.Call("txt", new Vector2((float)(x + 17.0), (float)(y + 494.0)), "A / ENTER    ACCEPT", 34, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
            ui.Call("txt", new Vector2((float)(x + 362.0), (float)(y + 494.0)), "B / ESC    DECLINE", 34, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
            hint = "Only accept the rider you invited.";
        }
        else if (state == "opening" || state == "syncing")
        {
            title = state == "opening" ? "CREATING RIDE" : "JOINING RIDE";
            line = state == "opening" ? "Connecting to the ride server." : "Loading your machines and drop zone.";
            hint = "B / Esc   Cancel";
        }
        else
        {
            string label = "INVITE CODE";
            string detail = "";
            if (state == "entry")
            {
                title = "JOIN WITH CODE";
                detail = string.Format(CultureInfo.InvariantCulture, "{0:D2}   /   {1:D2}", cursor + 1, length());
                note = "Type the digits or use the D-pad. Move past a zero to keep it.";
                hint = "‹ ›   Move      ↑ ↓   Change digit      A / Enter   Join      B / Esc   Back";
            }
            else if (state == "hosting")
            {
                title = "INVITE A FRIEND";
                label = "YOUR INVITE CODE";
                detail = _network();
                note = "Share privately. This invite expires in five minutes.";
                hint = "B / Esc   Stop hosting";
            }
            else if (state == "connecting")
            {
                title = "CONNECTING";
                line = "Sending your request to the host.";
                hint = "B / Esc   Cancel";
            }
            else if (state == "starting")
            {
                title = "WAITING FOR HOST";
                line = "Your friend needs to approve the ride on their screen.";
                hint = "B / Esc   Cancel";
            }
            ui.Call("txt", new Vector2((float)x, (float)(y + 328.0)), label, 27, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
            ui.Call("txt", new Vector2((float)edge, (float)(y + 328.0)), detail, 22, ui.Get("DIM").AsColor(), ui.Get("body").As<Font>(), 2);
            _numbers(ui, x, y + 354.0);
        }
        ui.Call("txt", new Vector2((float)(x - 11.0), (float)(y + 199.0)), title, 94, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
        ui.Call("txt", new Vector2((float)x, (float)(y + 250.0)), line, 26, ui.Get("PAPER").AsColor());
        if (!string.IsNullOrEmpty(note))
        {
            ui.Call("txt", new Vector2((float)x, (float)(y + 534.0)), note, 23, ui.Get("PAPER").AsColor());
        }
        if (!string.IsNullOrEmpty(message) && state != "approve" && !(state == "starting" && online()))
        {
            ui.Call("txt", new Vector2((float)x, (float)(y + 576.0)), message, 22, ui.Get("YELLOW").AsColor());
        }
        ui.Call("gradient", x, y + 610.0, WIDTH, 1.0, new Color("ffffff5a"), new Color("ffffff00"));
        ui.Call("slash", x, y + 650.0, 50.0, 5.0, ui.Get("CYAN").AsColor(), 3.0);
        ui.Call("txt", new Vector2((float)(x + 67.0), (float)(y + 661.0)), "TWO RIDERS", 26, ui.Get("CYAN").AsColor(), ui.Get("DISPLAY").As<Font>());
        ui.Call("txt", new Vector2((float)x, (float)(y + 704.0)), "Pick your vehicle under Rider 1 in each garage.", 23);
        ui.Call("txt", new Vector2((float)x, (float)(y + 742.0)), "You each control your own camera. Tracks last for this ride.", 23);
        ui.Call("txt", new Vector2((float)x, (float)(size.Y - 55.0)), hint, 23, ui.Get("PAPER").AsColor());
        RideGame game = ui.Get("game").As<RideGame>();
        if (game != null)
        {
            string ride = RideGame.RIDES[game.selection[0].AsInt32()].AsString();
            ui.Call("txt", new Vector2((float)(size.X - 80.0), (float)(size.Y - 54.0)), "RIDER 1    /    " + ride.ToUpperInvariant(), 35, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>(), 2, 4);
        }
    }

    public void _online(Node2D ui, double x, double y)
    {
        ui.Call("mark", x, y + 63.0, 1.0);
        ui.Call("txt", new Vector2((float)(x + 86.0), (float)(y + 85.0)), "SLIPCREST    /    ONLINE", 21, ui.Get("PAPER").AsColor());
        string title = "RIDE TOGETHER";
        string note = "Free ride    /    Up to 10 riders";
        string hint = "↑ ↓   Select       A / Enter   Open       B / Esc   Back";
        if (state == "choose")
        {
            float left = (float)x, top = (float)y;
            string[] labels = ["Create ride", "Join with code", "Browse rides", "Create public ride", "Reopen camp"];
            string[] values = ["Code only", "4 digits", "Public", "Listed", "New code"];
            string drop = RideGame.PlaceName(zone);
            note = "Online free ride    /    Up to 10 riders";
            for (int i = -1; i < (has_camp ? 5 : 4); i++)
            {
                float row = top + 274 + 66 * (i + 1) + (i == -1 ? 0 : 12);
                bool active = choice == i;
                ui.Call("menu_choice", left, row, 702, 60, i == -1 ? "Drop zone" : labels[i],
                    i == -1 ? $"‹   {drop}   ›" : values[i], active, i == -1);
            }
            string detail = choice switch
            {
                -1 => CoastDrops.Description(zone),
                0 or 3 when dry_launch => "Heron Wash is local. This ride starts in Launch Valley.",
                0 => $"Start at {drop}. Share the four-digit code with friends.",
                1 => "Enter the four digits from your friend's pause menu.",
                2 => "Choose a public ride with a free seat.",
                3 => $"Start at {drop}. Anyone browsing public rides can join.",
                _ => "Return to your saved start and tracks with a new code."
            };
            ui.Call("txt", new Vector2(left, top + 716), detail, 22);
            if (choice is 0 or 1 && addresses.Count > 1)
                ui.Call("txt", new Vector2(left, top + 749), "← →   Network    /    Internet, private pair or LAN", 20, ui.Get("DIM").AsColor());
            if (choice == -1)
                hint = "← →   Change drop       A / Enter   Done       B / Esc   Back";
            else if (choice is 0 or 3)
                hint = "LB RB / Q E   Drop zone       A / Enter   Create       B / Esc   Back";
        }
        else if (state == "browse")
        {
            title = "PUBLIC RIDES";
            note = loaded ? string.Format(CultureInfo.InvariantCulture, "Live now    /    {0} rides", rides.Count) : "Finding rides…";
            hint = "↑ ↓   Select       A / Enter   Join       B / Esc   Back";
            if (rides.Count == 0 && loaded)
            {
                ui.Call("txt", new Vector2((float)x, (float)(y + 389.0)), "No public rides yet", 46, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
                ui.Call("txt", new Vector2((float)x, (float)(y + 443.0)), "Go back and create the first public ride.", 24, ui.Get("DIM").AsColor());
            }
            int at = Array.IndexOf(rides.Select(row => row.AsGodotArray()[0].AsString()).ToArray(), selected_code);
            int first = Math.Clamp(at - 3, 0, Math.Max(0, rides.Count - 7));
            for (int i = first; i < Math.Min(first + 7, rides.Count); i++)
            {
                GArray row = rides[i].AsGodotArray();
                double top = y + 289.0 + (i - first) * 65.0;
                bool active = i == at;
                string label = row[2].AsInt32() < 10 ? $"{row[2].AsInt32()} / 10" : "FULL";
                ui.Call("menu_choice", x, top, WIDTH - 24, 59, row[1], label, active);
            }
            if (at < 0 && rides.Count != 0)
            {
                ui.Call("txt", new Vector2((float)x, (float)(y + 762.0)), "Ride closed. Select another with ↑ ↓.", 20, ui.Get("YELLOW").AsColor());
            }
        }
        else if (state == "entry")
        {
            title = "JOIN A RIDE";
            note = "Enter a four-digit code";
            _numbers(ui, x, y + 342.0);
            ui.Call("txt", new Vector2((float)x, (float)(y + 502.0)), "Use the number keys or change each digit with the D-pad.", 23, ui.Get("PAPER").AsColor());
            hint = "‹ ›   Move       ↑ ↓   Digit       A / Enter   Join       B / Esc   Back";
        }
        else
        {
            title = state == "opening" ? "CREATING RIDE" : "JOINING RIDE";
            note = "Connecting to the ride server…";
            hint = "B / Esc   Cancel";
        }
        ui.Call("txt", new Vector2((float)(x - 7.0), (float)(y + 196.0)), title, 93, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>());
        ui.Call("txt", new Vector2((float)x, (float)(y + 247.0)), note, 25, ui.Get("CYAN").AsColor());
        if (!string.IsNullOrEmpty(message))
        {
            ui.Call("txt", new Vector2((float)x, (float)(y + 788.0)), message, 22, ui.Get("YELLOW").AsColor());
        }
        ui.Call("box", x, y + 806.0, WIDTH - 24.0, 1.0, new Color("ffffff40"));
        ui.Call("txt", new Vector2((float)x, (float)(y + 854.0)), hint, 22, ui.Get("PAPER").AsColor());
    }
}
