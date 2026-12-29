using Godot;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using GArray = Godot.Collections.Array;
using Devices = Godot.Input;

namespace Slipcrest.Input;

/// <summary>Physical controls for two keyboard halves or independent pads. Menu shortcuts stay separate.</summary>
public partial class DriverInput : RefCounted
{
    private const int None = -1, Left = -2, Right = -3, Pad = 2;
    private enum Binding
    {
        Gas, Brake, TurnLeft, TurnRight, NoseUp, NoseDown, LeanLeft, LeanRight,
        Drift, Rear, Camera, Reset, Tow, Down, Up, Clutch, Gate, Undo, LookLeft, LookRight, LookUp, LookDown, Hud
    }

    public static double Axis(double v) => Sign(v) * Clamp((Abs(v) - .13) / .87, 0, 1);
    public static double Physical(int code) => Devices.IsPhysicalKeyPressed((Key)code) ? 1 : 0;

    public GArray Poll(int id, bool manual, bool building)
    {
        if (id == None) return new GArray { 0.0, 0.0, 0.0, 0.0, 0.0, false, Vector2.Zero, false, false };
        if (id < 0)
        {
            var row = _codes[id == Right ? 1 : 0];
            double Read(Binding action) => Physical(row[(int)action]);
            double Pair(Binding plus, Binding minus) => Read(plus) - Read(minus);
            var pan = new Vector2((float)Pair(Binding.LookRight, Binding.LookLeft), (float)Pair(Binding.LookDown, Binding.LookUp));
            return new GArray
            {
                Read(Binding.Gas), Read(Binding.Brake), Pair(Binding.TurnRight, Binding.TurnLeft),
                Pair(Binding.NoseDown, Binding.NoseUp), Pair(Binding.LeanRight, Binding.LeanLeft),
                Read(Binding.Drift) > 0, pan, Read(Binding.Rear) > 0, manual && Read(Binding.Clutch) > 0
            };
        }
        bool Press(Binding action) => Devices.IsJoyButtonPressed(id, (JoyButton)_codes[Pad][(int)action]);
        bool Original(Binding action) => _codes[Pad][(int)action] == _stock[Pad][(int)action] && Press(action);
        double Stick(JoyAxis axis) => Axis(Devices.GetJoyAxis(id, axis));
        double turn = Stick(JoyAxis.LeftX), pitch = -Stick(JoyAxis.LeftY);
        int roll = (Press(Binding.LeanRight) ? 1 : 0) - (Press(Binding.LeanLeft) ? 1 : 0);
        double gas = Max(0, Stick(JoyAxis.TriggerRight)), brake = Max(0, Stick(JoyAxis.TriggerLeft));
        var look = new Vector2((float)Stick(JoyAxis.RightX), (float)Stick(JoyAxis.RightY));
        if (!manual && Original(Binding.Up)) gas = 1;
        if (!manual && Original(Binding.Down)) brake = 1;
        if (!building && Original(Binding.Undo)) turn = -1;
        if (!building && Original(Binding.Gate)) turn = 1;
        return new GArray { gas, brake, turn, pitch, roll, Press(Binding.Drift), look, Press(Binding.Rear), manual && Press(Binding.Clutch) };
    }

    private static readonly double[] Response = [1.65, 1, .72, .45];
    private static readonly double[] Steering = [1.53, 1, .73, .52];
    private static readonly double[] AirControl = [.65, 1, 1.42];

    public static GArray Shape(GArray input, VehicleDynamics m, int steer, int gas, int air, int assist)
    {
        if (steer == 1 && gas == 1 && air == 1 && assist == 0) return input;
        var a = input.Duplicate();
        double turn = a[2].AsDouble();
        a[0] = Min(1, Pow(Max(a[0].AsDouble(), 0), Response[gas]) * (gas == 3 ? 1.18 : 1));
        turn = Sign(turn) * Pow(Abs(turn), Steering[steer]);
        a[2] = turn;
        if (!m.Grounded)
        {
            for (int i = 2; i < 5; ++i) a[i] = Clamp(a[i].AsDouble() * AirControl[air], -1, 1);
        }
        else if (assist != 0 && m.Velocity.Dot(m.Orientation.Z) > 4)
        {
            double slip = Atan2(m.Velocity.Dot(m.Orientation.X), m.Velocity.Dot(m.Orientation.Z));
            a[2] = Clamp(turn + Clamp(slip, -.8, .8) * (1 - Abs(turn)) * assist * .44, -1, 1);
        }
        return a;
    }

    private static Key Code(InputEventKey key) => key.PhysicalKeycode != Key.None ? key.PhysicalKeycode : key.Keycode;

    public bool HudReleased(InputEvent input, int owner) => input switch
    {
        InputEventJoypadButton { Pressed: false } pad when owner >= 0 =>
            pad.Device == owner && (int)pad.ButtonIndex == _codes[Pad][(int)Binding.Hud],
        InputEventKey { Pressed: false } key when owner is Left or Right =>
            (int)Code(key) == _codes[owner == Right ? 1 : 0][(int)Binding.Hud],
        _ => false
    };

    // M is a map shortcut unless the player bound it to a driving action.
    // In split screen M still confirms the second keyboard's menus.
    internal bool MapKey(InputEvent input) => input is InputEventKey { Pressed: true, Echo: false } key &&
        Code(key) == Key.M && !_codes[0].Contains((int)Key.M) && !_codes[1].Contains((int)Key.M);

    public GArray Command(InputEvent input, bool solo, GArray slots)
    {
        int id = None, at = -1;
        switch (input)
        {
            case InputEventKey { Pressed: true, Echo: false } key:
                var code = Code(key);
                if (code is Key.Escape or Key.F11) return new GArray { Left, code == Key.Escape ? "pause" : "fullscreen" };
                for (int i = 0; i < Pad; ++i)
                {
                    at = Array.IndexOf(_codes[i], (int)code);
                    if (at < 0) continue;
                    id = i == 0 ? Left : Right;
                    break;
                }
                break;
            case InputEventJoypadButton { Pressed: true } pad:
                if (pad.ButtonIndex == JoyButton.Start) return new GArray { pad.Device, "pause" };
                at = Array.IndexOf(_codes[Pad], (int)pad.ButtonIndex);
                if (at >= 0) id = pad.Device;
                break;
            case InputEventJoypadMotion stick when stick.Axis <= JoyAxis.TriggerRight:
                float value = stick.Axis >= JoyAxis.TriggerLeft ? stick.AxisValue : Abs(stick.AxisValue);
                if (value > .29) id = stick.Device;
                break;
        }
        if (solo && id != None && at != (int)Binding.Hud) slots[0] = id;
        var command = (Binding)at is Binding.Camera or Binding.Reset or Binding.Tow or Binding.Down or Binding.Up
            or Binding.Gate or Binding.Undo or Binding.Hud;
        return new GArray { id, command ? _names[at] : "" };
    }
}
