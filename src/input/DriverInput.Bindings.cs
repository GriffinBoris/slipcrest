using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Storage;

namespace Slipcrest.Input;

public partial class DriverInput
{
    private static readonly string[] Sections = ["keyboard1", "keyboard2", "gamepad"];
    private int[][] _stock = [];
    private int[][] _codes = [];
    private string[] _names = [];
    private HashSet<int> _buttons = new();

    // Publish a fresh menu snapshot only when a layout changes. The simulation
    // reads managed arrays and never looks up action names while polling.
    public GArray Mapping { get; private set; } = new();

    public void Configure(GArray layouts, string[] actions, int[] buttons)
    {
        _names = actions;
        _buttons = new HashSet<int>(buttons);
        _stock = layouts.Select(layout => layout.AsGodotArray().Select(item => item.AsInt32()).ToArray()).ToArray();
        Reset();
    }

    private void Publish()
    {
        var mapping = new GArray();
        foreach (int[] row in _codes)
        {
            var codes = new GArray();
            foreach (int code in row) codes.Add(code);
            mapping.Add(codes);
        }
        Mapping = mapping;
    }

    public void Reset()
    {
        _codes = _stock.Select(row => (int[])row.Clone()).ToArray();
        Publish();
    }

    private bool Allowed(int column, int index, int code)
    {
        if (column != Pad)
            return code > 0 && code < (int)Key.Unknown && (Key)code is not (Key.Escape or Key.F11)
                && OS.GetKeycodeString((Key)code).Length > 0;
        if (_stock[Pad][index] < 0) return code == _stock[Pad][index];
        return _buttons.Contains(code) || (JoyButton)code is >= JoyButton.Misc1 and <= JoyButton.Touchpad;
    }

    public void Read(string file)
    {
        using var cfg = new ConfigFile();
        if (!SettingsFile.Read(file, text => SettingsFile.Parse(cfg, text), out _)) return;
        var next = new int[Sections.Length][];
        var seen = new HashSet<int>();
        for (int col = 0; col < next.Length; col++)
        {
            if (col == Pad) seen.Clear();
            next[col] = new int[_names.Length];
            for (int i = 0; i < _names.Length; i++)
            {
                var v = cfg.GetValue(Sections[col], _names[i], _stock[col][i]);
                if (v.VariantType != Variant.Type.Int || v.AsInt64() is < int.MinValue or > int.MaxValue) return;
                int code = v.AsInt32();
                if (!Allowed(col, i, code) || !seen.Add(code)) return;
                next[col][i] = code;
            }
        }
        _codes = next;
        Publish();
    }

    public bool Save(string path)
    {
        if (string.IsNullOrEmpty(path)) return true;
        using var cfg = new ConfigFile();
        for (int column = 0; column < Sections.Length; column++)
            for (int i = 0; i < _names.Length; i++) cfg.SetValue(Sections[column], _names[i], _codes[column][i]);
        return SettingsFile.Save(path, cfg);
    }

    // -2 marks a reserved button. -1 means there was no conflicting action.
    public Vector2I Assign(int col, int row, int code)
    {
        if ((uint)col >= _codes.Length || (uint)row >= _names.Length || !Allowed(col, row, code)) return new(-2, -1);
        var prior = _codes[col][row];
        var swapped = new Vector2I(-1, -1);
        for (int i = col == Pad ? Pad : 0; i < (col == Pad ? 3 : Pad); i++)
        {
            int other = Array.IndexOf(_codes[i], code);
            if (other < 0 || code == prior) continue;
            _codes[i][other] = prior;
            swapped = new(i, other);
            break;
        }
        _codes[col][row] = code;
        Publish();
        return swapped;
    }
}
