using Godot;
using System.Runtime.InteropServices;

namespace Slipcrest.Simulation.Terrain;

// Where people built with a shovel, two metres are too coarse for the lip of a jump. A small sheet
// holds what the survey lacks there in cells of half a metre: height to add, none at its border, and
// colour. It is read here and in shaders/island.gdshaderinc alike.
internal static partial class Island
{
    private static readonly byte[] Sheet = Godot.FileAccess.GetFileAsBytes("res://assets/island/sheet.bin");
    private static readonly int Left = Head(0), Top = Head(1), Columns = Head(2), Rows = Head(3);
    private static readonly byte[] Lack = Sheet[16..(16 + 2 * Columns * Rows)];

    private static int Head(int at) => MemoryMarshal.Cast<byte, int>(Sheet)[at];

    /// <summary>The corner of the sheet and its size in metres.</summary>
    internal static Vector4 SheetArea => new(Left, Top, .5f * Columns, .5f * Rows);
    internal static Image SheetHeightImage() => Image.CreateFromData(Columns, Rows, false, Image.Format.R16, Lack);
    internal static Image SheetTintImage() => Mipped(Sheet[(16 + Lack.Length)..], Columns, Rows);
}
