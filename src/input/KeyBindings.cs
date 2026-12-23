#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using System.Globalization;
using Slipcrest.Input;

namespace Slipcrest.Runtime;

public partial class KeyBindings : RefCounted
{
    // Stable action names go on disk. Menu navigation remains available even
    // when the rider assigns Enter, Space, or the D-pad to a different action.
    public const string FILE = "user://controls.cfg";
    public static readonly GArray ACTIONS = new GArray
    {
        "gas",
        "brake",
        "left",
        "right",
        "nose_up",
        "nose_down",
        "lean_left",
        "lean_right",
        "drift",
        "look_back",
        "cam",
        "reset",
        "tow",
        "shift_down",
        "shift_up",
        "clutch",
        "gate",
        "undo",
        "look_left",
        "look_right",
        "look_up",
        "look_down",
        "hud"
    };
    public static readonly GArray LABELS = new GArray
    {
        "Throttle",
        "Brake / Reverse",
        "Steer / Yaw left",
        "Steer / Yaw right",
        "Nose up",
        "Nose down",
        "Lean / Roll left",
        "Lean / Roll right",
        "Rear brake / Drift / Whip",
        "Look back",
        "Cycle camera",
        "Recover",
        "Tow / Release",
        "Shift down",
        "Shift up",
        "Clutch",
        "Place gate",
        "Undo gate",
        "Look left",
        "Look right",
        "Look up",
        "Look down",
        "Toggle HUD"
    };
    public static readonly GArray DEFAULTS = new GArray
    {
        new GArray
        {
            (int)Key.W,
            (int)Key.S,
            (int)Key.A,
            (int)Key.D,
            (int)Key.Q,
            (int)Key.E,
            (int)Key.Z,
            (int)Key.X,
            (int)Key.Shift,
            (int)Key.V,
            (int)Key.C,
            (int)Key.R,
            (int)Key.T,
            (int)Key.Key1,
            (int)Key.Key2,
            (int)Key.G,
            (int)Key.F,
            (int)Key.Backspace,
            (int)Key.Key3,
            (int)Key.Key4,
            (int)Key.Key5,
            (int)Key.Key6,
            (int)Key.H
        },
        new GArray
        {
            (int)Key.Up,
            (int)Key.Down,
            (int)Key.Left,
            (int)Key.Right,
            (int)Key.I,
            (int)Key.K,
            (int)Key.J,
            (int)Key.L,
            (int)Key.P,
            (int)Key.B,
            (int)Key.N,
            (int)Key.O,
            (int)Key.U,
            (int)Key.Bracketleft,
            (int)Key.Bracketright,
            (int)Key.Period,
            (int)Key.Backslash,
            (int)Key.Delete,
            (int)Key.Kp4,
            (int)Key.Kp6,
            (int)Key.Kp8,
            (int)Key.Kp2,
            (int)Key.Kp0
        },
        new GArray
        {
            -1,
            -2,
            -3,
            -4,
            -5,
            -6,
            (int)JoyButton.LeftShoulder,
            (int)JoyButton.RightShoulder,
            (int)JoyButton.A,
            (int)JoyButton.B,
            (int)JoyButton.X,
            (int)JoyButton.Y,
            (int)JoyButton.LeftStick,
            (int)JoyButton.DpadDown,
            (int)JoyButton.DpadUp,
            (int)JoyButton.RightStick,
            (int)JoyButton.DpadRight,
            (int)JoyButton.DpadLeft,
            -7,
            -8,
            -9,
            -10,
            (int)JoyButton.Back
        }
    };
    public static readonly GArray AXES = new GArray { "RT", "LT", "LS left", "LS right", "LS down", "LS up", "RS left", "RS right", "RS up", "RS down" };
    public static readonly GDict BUTTONS = new GDict
    {
        [(int)JoyButton.A] = "A",
        [(int)JoyButton.B] = "B",
        [(int)JoyButton.X] = "X",
        [(int)JoyButton.Y] = "Y",
        [(int)JoyButton.LeftShoulder] = "LB",
        [(int)JoyButton.RightShoulder] = "RB",
        [(int)JoyButton.LeftStick] = "L3",
        [(int)JoyButton.RightStick] = "R3",
        [(int)JoyButton.Back] = "View",
        [(int)JoyButton.DpadLeft] = "D-pad left",
        [(int)JoyButton.DpadRight] = "D-pad right",
        [(int)JoyButton.DpadUp] = "D-pad up",
        [(int)JoyButton.DpadDown] = "D-pad down"
    };
    public DriverInput driver = new DriverInput();
    public GArray mapping
    {
        get => driver.Mapping;
    }
    public int row = 0;
    public int col = 0;
    public bool capturing = false;
    public string message = "";
    public string path = "";

    public KeyBindings()
    {
        driver.Configure(DEFAULTS, ACTIONS.Select(item => item.AsString()).ToArray(), new GArray(BUTTONS.Keys).Select(item => item.AsInt32()).ToArray());
    }

    public void begin(int id)
    {
        col = id >= 0 ? 2 : (id == -3 ? 1 : 0);
        row = col == 2 ? 6 : 0;
        capturing = false;
        message = "";
    }

    public string label(int column, int index)
    {
        int code = mapping[column].AsGodotArray()[index].AsInt32();
        if (column == 2)
        {
            return code < 0 ? AXES[-1 - code].AsString() : BUTTONS.GetValueOrDefault(code, string.Format(CultureInfo.InvariantCulture, "Button {0}", code)).AsString();
        }
        int localized = DisplayServer.GetName() == "headless" ? code : (int)DisplayServer.KeyboardGetKeycodeFromPhysical((Key)code);
        return OS.GetKeycodeString((Key)(localized != 0 ? localized : code));
    }

    public void read(string file)
    {
        path = file;
        driver.Read(file);
    }

    public void save()
    {
        if (!driver.Save(path))
        {
            message = "Changes apply for this session only. Could not write the controls file.";
        }
    }

    public void assign(int code)
    {
        Vector2I swap = driver.Assign(col, row, code);
        if (swap.X == -2)
        {
            message = "Reserved control. Try another.";
            return;
        }
        message = LABELS[row].AsString() + " updated";
        if (swap.X >= 0)
        {
            message = "Swapped with " + LABELS[swap.Y].AsString() + " on " + new GArray { "Keyboard 1", "Keyboard 2", "Gamepad" }[swap.X].AsString();
        }
        capturing = false;
        save();
    }

    public void capture(InputEvent e)
    {
        if (e is InputEventKey && e.IsPressed() && !((InputEventKey)e).Echo)
        {
            int code = (int)(((InputEventKey)e).PhysicalKeycode != 0 ? ((InputEventKey)e).PhysicalKeycode : ((InputEventKey)e).Keycode);
            if ((Key)code == Key.Escape)
            {
                capturing = false;
                message = "";
            }
            else if (col != 2)
            {
                assign(code);
            }
        }
        else if (e is InputEventJoypadButton && e.IsPressed())
        {
            if (((InputEventJoypadButton)e).ButtonIndex == JoyButton.Start)
            {
                capturing = false;
                message = "";
            }
            else if (col == 2)
            {
                assign((int)((InputEventJoypadButton)e).ButtonIndex);
            }
        }
    }

    public void navigate(string cmd)
    {
        message = "";
        if (cmd == "left" || cmd == "right")
        {
            col = Mathf.PosMod(col + (cmd == "right" ? 1 : -1), 3);
        }
        else if (cmd == "up" || cmd == "down")
        {
            row = Mathf.PosMod(row + (cmd == "down" ? 1 : -1), ACTIONS.Count + 1);
        }
        else if (cmd == "ok")
        {
            if (row == ACTIONS.Count)
            {
                driver.Reset();
                message = "Both keyboards and gamepad restored";
                save();
            }
            else if (mapping[col].AsGodotArray()[row].AsInt32() < 0)
            {
                message = "Analog axes are fixed. Change the layout in Steam Input.";
            }
            else
            {
                capturing = true;
            }
        }
    }
}
