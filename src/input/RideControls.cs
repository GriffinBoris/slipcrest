#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Input;

namespace Slipcrest.Runtime;

public partial class RideControls : RefCounted
{
    public const int LEFT = -2;
    public const int RIGHT = -3;
    public const int NONE = -1;
    public const int PAD = 2;
    public KeyBindings binds = new KeyBindings();
    public GArray slots = new GArray { LEFT, NONE };
    private readonly HashSet<Vector2I> _held = [];
    public int reconnect = -1;
    // Prompts follow the device that sent the last command.
    public bool pad = Godot.Input.GetConnectedJoypads().Count > 0;

    public static string label(int id) => id switch
    {
        LEFT => "KEYBOARD 1",
        RIGHT => "KEYBOARD 2",
        NONE => "JOIN",
        _ => "PAD " + (id + 1)
    };

    internal static int Column(int id) => id >= 0 ? PAD : id == RIGHT ? 1 : 0;
    public static double axis(double v) => DriverInput.Axis(v);
    public static double key(int k) => DriverInput.Physical(k);

    public string hint(int slot, string action) => binds.label(Column(slot), KeyBindings.ACTIONS.IndexOf(action));
    public GArray poll(int i) => poll(i, false, false);
    public GArray poll(int i, bool manual, bool building) => binds.driver.Poll(slots[i].AsInt32(), manual, building);
    public bool released_hud(InputEvent e, int owner) => binds.driver.HudReleased(e, owner);
    public GArray ride_event(InputEvent e, bool solo) => binds.driver.Command(e, solo, slots);

    public GArray @event(InputEvent e)
    {
        switch (e)
        {
            case InputEventJoypadButton { Pressed: true } button:
                return new GArray { e.Device, Button(button.ButtonIndex) };
            case InputEventJoypadMotion { Axis: JoyAxis.LeftX or JoyAxis.LeftY } stick:
                return new GArray { e.Device, Stick(stick) };
            case InputEventKey { Pressed: true, Echo: false } key:
                var code = DriverInput.Code(key);
                int id = code is Key.M or Key.N or Key.O or Key.U or Key.KpEnter or Key.Bracketleft or Key.Bracketright ? RIGHT : LEFT;
                return new GArray { id, Shortcut(code) };
            default:
                return new GArray { NONE, "" };
        }
    }

    private string Stick(InputEventJoypadMotion stick)
    {
        var axis = new Vector2I(stick.Device, (int)stick.Axis);
        double travel = Math.Abs(stick.AxisValue);
        if (travel < .31) _held.Remove(axis);
        if (travel > .67 && _held.Add(axis))
        {
            if (stick.Axis == JoyAxis.LeftX) return stick.AxisValue < 0 ? "left" : "right";
            return stick.AxisValue < 0 ? "up" : "down";
        }
        return "";
    }

    private static string Button(JoyButton button) => button switch
    {
        JoyButton.A => "ok",
        JoyButton.B => "back",
        JoyButton.Start => "pause",
        JoyButton.Y => "reset",
        JoyButton.X => "cam",
        JoyButton.LeftStick => "tow",
        JoyButton.Back => "hud",
        JoyButton.LeftShoulder => "prev_tab",
        JoyButton.RightShoulder => "next_tab",
        JoyButton.DpadDown => "down",
        JoyButton.DpadUp => "up",
        JoyButton.DpadLeft => "left",
        JoyButton.DpadRight => "right",
        _ => ""
    };

    private static string Shortcut(Key code) => code switch
    {
        Key.Q => "prev_tab",
        Key.E => "next_tab",
        Key.Up or Key.W => "up",
        Key.Down or Key.S => "down",
        Key.Left or Key.A => "left",
        Key.Right or Key.D => "right",
        Key.Enter or Key.Space or Key.KpEnter or Key.M => "ok",
        Key.Escape => "pause",
        Key.R or Key.O => "reset",
        Key.C or Key.N => "cam",
        Key.T or Key.U => "tow",
        Key.F => "gate",
        Key.G => "clutch",
        Key.Backspace => "back",
        Key.Key1 or Key.Bracketleft => "shift_down",
        Key.Key2 or Key.Bracketright => "shift_up",
        Key.H => "hud",
        Key.F11 => "fullscreen",
        _ => ""
    };
}
