#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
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
    public GDict stick_ready = new GDict();
    public int reconnect = -1;
    // Prompts follow the device that sent the last command.
    public bool pad = Godot.Input.GetConnectedJoypads().Count > 0;

    public static string label(int id)
    {
        if (id == LEFT)
        {
            return "KEYBOARD 1";
        }
        if (id == RIGHT)
        {
            return "KEYBOARD 2";
        }
        if (id == NONE)
        {
            return "JOIN";
        }
        return "PAD " + (id + 1).ToString();
    }

    public static double axis(double v)
    {
        return DriverInput.Axis(v);
    }

    public static double key(int k)
    {
        return DriverInput.Physical(k);
    }

    public string hint(int slot, string action)
    {
        return binds.label(slot >= 0 ? PAD : (slot == RIGHT ? 1 : 0), KeyBindings.ACTIONS.IndexOf(action));
    }

    public GArray poll(int i) => poll(i, false, false);
    public GArray poll(int i, bool manual, bool building)
    {
        return binds.driver.Poll(slots[i].AsInt32(), manual, building);
    }

    public bool released_hud(InputEvent e, int owner)
    {
        return binds.driver.HudReleased(e, owner);
    }

    public GArray ride_event(InputEvent e, bool solo)
    {
        return binds.driver.Command(e, solo, slots);
    }

    public GArray @event(InputEvent e)
    {
        string cmd = "";
        int id = NONE;
        if (e is InputEventJoypadButton && e.IsPressed())
        {
            id = e.Device;
            cmd = new GDict
            {
                [(int)JoyButton.A] = "ok",
                [(int)JoyButton.B] = "back",
                [(int)JoyButton.Start] = "pause",
                [(int)JoyButton.Y] = "reset",
                [(int)JoyButton.X] = "cam",
                [(int)JoyButton.LeftStick] = "tow",
                [(int)JoyButton.Back] = "hud",
                [(int)JoyButton.LeftShoulder] = "prev_tab",
                [(int)JoyButton.RightShoulder] = "next_tab",
                [(int)JoyButton.DpadDown] = "down",
                [(int)JoyButton.DpadUp] = "up",
                [(int)JoyButton.DpadLeft] = "left",
                [(int)JoyButton.DpadRight] = "right"
            }.GetValueOrDefault((int)((InputEventJoypadButton)e).ButtonIndex, "").AsString();
        }
        else if (e is InputEventJoypadMotion && new GArray { (int)JoyAxis.LeftX, (int)JoyAxis.LeftY }.Contains((int)((InputEventJoypadMotion)e).Axis))
        {
            id = e.Device;
            Vector2I k = new Vector2I(id, (int)((InputEventJoypadMotion)e).Axis);
            if (Math.Abs(((InputEventJoypadMotion)e).AxisValue) < .31)
            {
                stick_ready[k] = true;
            }
            if (Math.Abs(((InputEventJoypadMotion)e).AxisValue) > .67 && stick_ready.GetValueOrDefault(k, true).AsBool())
            {
                stick_ready[k] = false;
                if (((InputEventJoypadMotion)e).Axis == JoyAxis.LeftX)
                {
                    cmd = ((InputEventJoypadMotion)e).AxisValue < 0 ? "left" : "right";
                }
                else
                {
                    cmd = ((InputEventJoypadMotion)e).AxisValue < 0 ? "up" : "down";
                }
            }
        }
        else if (e is InputEventKey && e.IsPressed() && !((InputEventKey)e).Echo)
        {
            int code = (int)(((InputEventKey)e).PhysicalKeycode != 0 ? ((InputEventKey)e).PhysicalKeycode : ((InputEventKey)e).Keycode);
            id = new GArray { (int)Key.M, (int)Key.N, (int)Key.O, (int)Key.U, (int)Key.KpEnter, (int)Key.Bracketleft, (int)Key.Bracketright }.Contains(code) ? RIGHT : LEFT;
            if ((Key)code == Key.Q)
            {
                cmd = "prev_tab";
            }
            else if ((Key)code == Key.E)
            {
                cmd = "next_tab";
            }
            else if ((Key)code == Key.Up || (Key)code == Key.W)
            {
                cmd = "up";
            }
            else if ((Key)code == Key.Down || (Key)code == Key.S)
            {
                cmd = "down";
            }
            else if ((Key)code == Key.Left || (Key)code == Key.A)
            {
                cmd = "left";
            }
            else if ((Key)code == Key.Right || (Key)code == Key.D)
            {
                cmd = "right";
            }
            else if ((Key)code == Key.Enter || (Key)code == Key.Space || (Key)code == Key.KpEnter || (Key)code == Key.M)
            {
                cmd = "ok";
            }
            else if ((Key)code == Key.Escape)
            {
                cmd = "pause";
            }
            else if ((Key)code == Key.R || (Key)code == Key.O)
            {
                cmd = "reset";
            }
            else if ((Key)code == Key.C || (Key)code == Key.N)
            {
                cmd = "cam";
            }
            else if ((Key)code == Key.T || (Key)code == Key.U)
            {
                cmd = "tow";
            }
            else if ((Key)code == Key.F)
            {
                cmd = "gate";
            }
            else if ((Key)code == Key.G)
            {
                cmd = "clutch";
            }
            else if ((Key)code == Key.Backspace)
            {
                cmd = "back";
            }
            else if ((Key)code == Key.Key1 || (Key)code == Key.Bracketleft)
            {
                cmd = "shift_down";
            }
            else if ((Key)code == Key.Key2 || (Key)code == Key.Bracketright)
            {
                cmd = "shift_up";
            }
            else if ((Key)code == Key.H)
            {
                cmd = "hud";
            }
            else if ((Key)code == Key.F11)
            {
                cmd = "fullscreen";
            }
        }
        return new GArray { id, cmd };
    }
}
