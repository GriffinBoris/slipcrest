using Godot;

namespace Slipcrest.Runtime;

internal readonly struct AtlasInk(Node2D canvas)
{
    internal static readonly Color Paper = new(0xf7f4ecff), Dim = new(0xacbdc4ff);
    internal static readonly Color Cyan = new(0x54dcf6ff), Copper = new(0xff6228ff), Amber = new(0xffd880ff);
    internal static readonly Color Black = new(0x0a141eff), Slate = new(0x142432ff), Edge = new(0x2a3b47ff);
    private static readonly Color Shadow = new(0x0a141eea);
    internal readonly Node2D Ui = canvas;
    private readonly Font _body = canvas.Get("body").As<Font>();
    private readonly Font _display = canvas.Get("DISPLAY").As<Font>();

    internal void Plate(float x, float y, float w, float h, Color color) => Ui.DrawRect(new Rect2(x, y, w, h), color);
    internal void Dot(Vector2 at, float r, Color color) => Ui.DrawCircle(at, r, color, true, -1, true);

    internal float Width(string s, int size) => _display.GetStringSize(s, fontSize: size).X;

    internal void Label(float x, float y, string s, int size, Color ink, bool bold = false,
        int align = 0, int outline = 0, float maxWidth = 0)
    {
        var font = bold ? _display : _body;
        if (align != 0 || maxWidth > 0)
        {
            float w = font.GetStringSize(s, fontSize: size).X;
            if (maxWidth > 0 && w > maxWidth)
            {
                size = Math.Max(14, (int)(size * maxWidth / w));
                w = font.GetStringSize(s, fontSize: size).X;
            }
            x -= w * align * .5f;
        }
        var pos = new Vector2(x, y).Round();
        if (outline > 0) Ui.DrawStringOutline(font, pos, s, HorizontalAlignment.Left, -1, size, outline, Shadow);
        Ui.DrawString(font, pos, s, HorizontalAlignment.Left, -1, size, ink);
    }
}
