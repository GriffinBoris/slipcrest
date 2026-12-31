using Godot;
using System.Runtime.InteropServices;
using static System.Math;

namespace Slipcrest.Simulation.Terrain;

// Where people built with a shovel, two metres are too coarse for the lip of a jump or the edge
// of a quarry. Small sheets hold what the survey lacks there in cells of half a metre: height to
// add, none at the border, and colour. They lie side by side in one picture, which is read here
// and in shaders/island.gdshaderinc alike.
internal static partial class Island
{
    /// <summary>A sheet: its corner in metres, its size in cells and its first column in the picture.</summary>
    private readonly record struct Patch(int Left, int Top, int Columns, int Rows, int First);

    private const int Most = 4;
    private static readonly byte[] Sheet = Godot.FileAccess.GetFileAsBytes("res://assets/island/sheet.bin");
    private static readonly Patch[] Patches = Lay(MemoryMarshal.Cast<byte, int>(Sheet));
    private static readonly int Wide = Patches.Sum(patch => patch.Columns), Tall = Patches.Max(patch => patch.Rows);
    private static readonly byte[] Lack = Sheet[^(6 * Wide * Tall)..^(4 * Wide * Tall)];

    private static Patch[] Lay(ReadOnlySpan<int> head)
    {
        var patches = new Patch[head[0]];
        for (int i = 0, first = 0; i < patches.Length; first += patches[i++].Columns)
            patches[i] = new(head[4 * i + 1], head[4 * i + 2], head[4 * i + 3], head[4 * i + 4], first);
        return patches;
    }

    /// <summary>Whether a sheet holds this place. It draws all of its walls itself.</summary>
    internal static bool Sheeted(double x, double z) => Sheeted(x, z, out _, out _);

    private static bool Sheeted(double x, double z, out double u, out double v)
    {
        foreach (var patch in Patches)
        {
            (u, v) = (2 * (x - patch.Left) + .5, 2 * (z - patch.Top) + .5);
            if (!(u >= 1 && v >= 1 && u < patch.Columns - 1 && v < patch.Rows - 1)) continue;
            u += patch.First;
            return true;
        }
        u = v = 0;
        return false;
    }

    internal static Rect2[] Sheets => [.. Patches.Select(patch => new Rect2(patch.Left, patch.Top, .5f * patch.Columns, .5f * patch.Rows))];

    /// <summary>One sheet in each row: its corner and its size in metres.</summary>
    internal static Projection SheetArea
    {
        get
        {
            var rows = new Vector4[Most];
            for (int i = 0; i < Patches.Length; i++) rows[i] = new(Sheets[i].Position.X, Sheets[i].Position.Y, Sheets[i].Size.X, Sheets[i].Size.Y);
            Vector4 Column(int k) => new(rows[0][k], rows[1][k], rows[2][k], rows[3][k]);
            return new(Column(0), Column(1), Column(2), Column(3));
        }
    }

    internal static Image SheetHeightImage() => Image.CreateFromData(Wide, Tall, false, Image.Format.R16, Lack);
    internal static Image SheetTintImage() => Mipped(Sheet[^(4 * Wide * Tall)..], Wide, Tall);

    /// <summary>Where the sheer faces of the sheets stand. A mesh whose points lie farther apart than a face is
    /// thick would tear its edge into teeth, so brink() in shaders/island.gdshaderinc moves points onto the edge
    /// and the foot. Each cell holds how far it lies behind the nearest edge, how far the foot lies before that
    /// edge, which way is up, and whether there is a face within reach.</summary>
    internal static Image SheetBrinkImage()
    {
        const int reach = 14;
        const float sheer = 1.3f;
        var lean = new Vector2[Wide * Tall];
        var near = new int[Wide * Tall];
        Array.Fill(near, -1);
        // In cells: how far up from here the edge lies, and how far down the foot, or none.
        var edge = new Vector2[Wide * Tall];
        foreach (var patch in Patches)
        {
            Parallel.For(0, patch.Rows, row =>
            {
                for (int i = 0; i < patch.Columns; i++)
                {
                    double x = patch.Left + .5 * i, z = patch.Top + .5 * row;
                    lean[row * Wide + patch.First + i] = new((float)(Height(x + .5, z) - Height(x - .5, z)), (float)(Height(x, z + .5) - Height(x, z - .5)));
                }
            });
            Parallel.For(0, patch.Rows, row =>
            {
                for (int i = 0; i < patch.Columns; i++)
                {
                    int at = row * Wide + patch.First + i;
                    if (lean[at].Length() < sheer) continue;
                    var up = lean[at].Normalized();
                    float Way(int side)
                    {
                        for (float far = .5f; far < 7; far += .5f)
                        {
                            int x = i + (int)MathF.Round(side * far * up.X), z = row + (int)MathF.Round(side * far * up.Y);
                            if ((uint)x >= patch.Columns || (uint)z >= patch.Rows) break;
                            if (lean[z * Wide + patch.First + x].Length() < .8f * sheer) return far;
                        }
                        return 0;
                    }
                    edge[at] = new(Way(1), Way(-1));
                    if (edge[at].X > 0) near[at] = at;
                }
            });
        }
        // Hand the nearest face on, first over long steps, then over short ones.
        for (int step = 8; step > 0; step /= 2)
        {
            var before = (int[])near.Clone();
            Parallel.For(0, Tall, row =>
            {
                for (int i = 0; i < Wide; i++)
                {
                    int best = -1, least = reach * reach;
                    for (int z = Max(row - step, 0); z <= Min(row + step, Tall - 1); z += step)
                        for (int x = Max(i - step, 0); x <= Min(i + step, Wide - 1); x += step)
                        {
                            int face = before[z * Wide + x];
                            if (face < 0) continue;
                            int dx = face % Wide - i, dz = face / Wide - row, far = dx * dx + dz * dz;
                            if (far < least) (best, least) = (face, far);
                        }
                    near[row * Wide + i] = best;
                }
            });
        }
        var data = new byte[4 * Wide * Tall];
        Parallel.For(0, Tall, row =>
        {
            for (int i = 0; i < Wide; i++)
            {
                int at = row * Wide + i, face = near[at];
                if (face < 0) continue;
                var up = lean[face].Normalized();
                var off = new Vector2(i - face % Wide, row - face / Wide);
                // Beyond the end of a face there is no edge to follow.
                if (Abs(off.Cross(up)) > 3) continue;
                data[4 * at] = (byte)Clamp(Round(128 + 8 * (off.Dot(up) - edge[face].X)), 0, 255);
                data[4 * at + 1] = (byte)(edge[face].Y > 0 ? Min(255, 8 * (edge[face].X + edge[face].Y)) : 0);
                data[4 * at + 2] = (byte)Round(255 * (up.Angle() / Tau + .5));
                data[4 * at + 3] = 255;
            }
        });
        return Image.CreateFromData(Wide, Tall, false, Image.Format.Rgba8, data);
    }
}
