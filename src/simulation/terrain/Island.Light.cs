using Godot;
using static System.Math;

namespace Slipcrest.Simulation.Terrain;

// What the renderer needs of the survey. Everything here is worked out from the
// survey while the game loads, so no picture of it can fall out of step.
internal static partial class Island
{
    internal static Image HeightImage() => Mipped(Relief, Fine, Fine, Image.Format.R16);

    /// <summary>Moisture, loose cover, growth and the distance to a track plus 128.</summary>
    internal static Image StateImage()
    {
        var data = (byte[])States.Clone();
        for (int i = 0; i < Lines.Length; i++) data[4 * i + 3] = (byte)(Lines[i] + 128);
        return Image.CreateFromData(Coarse, Coarse, false, Image.Format.Rgba8, data);
    }

    internal static Image FlowImage() => Image.CreateFromData(Coarse, Coarse, false, Image.Format.Rg8, Flows);
    internal static Image LevelImage() => Image.CreateFromData(Coarse, Coarse, false, Image.Format.R16, Bytes(Levels));
    internal static Image ShoreImage() => Image.CreateFromData(Coarse, Coarse, false, Image.Format.Rgba16, Bytes(Shores));
    internal static Image SwellImage() => Image.CreateFromData(Broad, Broad, false, Image.Format.R16, Bytes(Swells));

    internal static Image TintImage() => Mipped(Tints, Coarse, Coarse);

    /// <summary>Sand, turf, litter and mud in one image. Lava, sandstone, salt and gravel in the other.</summary>
    internal static Image[] CoverImages()
    {
        var parts = new Image[2];
        Parallel.For(0, 2, k =>
        {
            var data = new byte[Coarse * Coarse * 4];
            for (int i = 0, n = 4 * k; i < data.Length; i += 4, n += 8)
                (data[i], data[i + 1], data[i + 2], data[i + 3]) = (Shares[n], Shares[n + 1], Shares[n + 2], Shares[n + 3]);
            parts[k] = Image.CreateFromData(Coarse, Coarse, false, Image.Format.Rgba8, data);
            parts[k].GenerateMipmaps();
        });
        return parts;
    }

    private static byte[] Bytes(ushort[] data)
    {
        var raw = new byte[data.Length * 2];
        Buffer.BlockCopy(data, 0, raw, 0, raw.Length);
        return raw;
    }

    /// <summary>Lights the ground. The first image holds the normal of the bed, how
    /// far it stands out from its surroundings and the open sky over it. The other
    /// two hold the height of the horizon in eight directions from east by south,
    /// which shades any slope for a sun in any place.</summary>
    internal static Image[] LightImages()
    {
        const int reach = 8;
        var land = new float[Coarse * Coarse];
        Parallel.For(0, Coarse, row =>
        {
            for (int i = 0, n = 4 * row * Fine; i < Coarse; i++, n += 4)
                land[row * Coarse + i] = Max(0, Raw(n) / 128f - 64);
        });
        byte[][] rims = [new byte[land.Length * 4], new byte[land.Length * 4]];
        for (int k = 0; k < 8; k++) Horizon(land, rims[k / 4], k);

        var light = new byte[Fine * Fine * 4];
        Parallel.For(0, Fine, row =>
        {
            // Noise hides the steps of eight bits on long, low slopes.
            uint noise = Grain(row);
            int up = Max(row - 1, 0), down = Min(row + 1, Fine - 1), high = Max(row - reach, 0), low = Min(row + reach, Fine - 1);
            for (int i = 0, at = row * Fine * 4; i < Fine; i++, at += 4)
            {
                float At(int x, int y) => Raw(2 * (Clamp(x, 0, Fine - 1) + y * Fine)) / 128f;
                Lean(light, at, (At(i - 1, row) - At(i + 1, row)) / 4, (At(i, up) - At(i, down)) / 4, ref noise);
                float bend = 4 * At(i, row) - At(i - reach, row) - At(i + reach, row) - At(i, high) - At(i, low);
                light[at + 2] = (byte)(127.5f + 127 * Clamp(bend / 14, -1, 1));
                float shut = 0;
                int near = (Min(i / 2, Coarse - 1) + Min(row / 2, Coarse - 1) * Coarse) * 4;
                foreach (var rim in rims)
                    for (int k = 0; k < 4; k++)
                    {
                        float sine = MathF.Sin(rim[near + k] * (MathF.PI / 3 / 255));
                        shut += sine * sine;
                    }
                light[at + 3] = (byte)(255 * (1 - shut / 8));
            }
        });
        // The sheets have the same in their own cells. Bend and sky change slowly and come from the survey.
        var close = new byte[4 * Wide * Tall];
        foreach (var patch in Patches)
            Parallel.For(0, patch.Rows, row =>
            {
                uint noise = Grain(row);
                for (int i = 0, at = 4 * (row * Wide + patch.First); i < patch.Columns; i++, at += 4)
                {
                    double x = patch.Left + .5 * i, z = patch.Top + .5 * row;
                    Lean(close, at, (float)(Height(x - .5, z) - Height(x + .5, z)), (float)(Height(x, z - .5) - Height(x, z + .5)), ref noise);
                    int near = 4 * ((int)(x + Half) / 2 + (int)(z + Half) / 2 * Fine);
                    (close[at + 2], close[at + 3]) = (light[near + 2], light[near + 3]);
                }
            });
        return [Mipped(light, Fine, Fine), .. rims.Select(rim => Image.CreateFromData(Coarse, Coarse, false, Image.Format.Rgba8, rim)), Mipped(close, Wide, Tall)];
    }

    private static Image Mipped(byte[] data, int wide, int tall, Image.Format format = Image.Format.Rgba8)
    {
        var image = Image.CreateFromData(wide, tall, false, format, data);
        image.GenerateMipmaps();
        return image;
    }

    private static uint Grain(int row) => (uint)row * 2654435769u | 1;

    // The ground part of a normal, from what the ground falls per metre.
    private static void Lean(byte[] light, int at, float x, float z, ref uint noise)
    {
        float scale = 127.5f / MathF.Sqrt(1 + x * x + z * z);
        noise ^= noise << 13;
        noise ^= noise >> 17;
        noise ^= noise << 5;
        light[at] = (byte)(127.5f + x * scale + (noise & 0xffff) / 65536f);
        light[at + 1] = (byte)(127.5f + z * scale + (noise >> 16) / 65536f);
    }

    // Walk every line of the grid from its far end toward the viewer and keep the
    // skyline seen so far. Points that sink below it can never matter again.
    private static void Horizon(float[] land, byte[] into, int direction)
    {
        int dx = direction is 7 or 0 or 1 ? 1 : direction is 3 or 4 or 5 ? -1 : 0;
        int dz = direction is >= 1 and <= 3 ? 1 : direction >= 5 ? -1 : 0;
        float pitch = 4 * MathF.Sqrt(dx * dx + dz * dz);
        int channel = direction & 3, lines = dx != 0 && dz != 0 ? 2 * Coarse - 1 : Coarse;
        Parallel.For(0, lines, () => new (float T, float H)[Coarse], (line, _, crest) =>
        {
            // Start each line on the edge that the direction points at.
            int x = dx > 0 ? Coarse - 1 : dx < 0 ? 0 : line, z = dz > 0 ? Coarse - 1 : dz < 0 ? 0 : line;
            if (dx != 0 && dz != 0)
            {
                if (line < Coarse) z = line;
                else x = line - Coarse + (dx > 0 ? 0 : 1);
            }
            int count = 0;
            for (float t = 0; (uint)x < Coarse && (uint)z < Coarse; x -= dx, z -= dz, t += pitch)
            {
                float h = land[x + z * Coarse], slope = 0;
                float To(int i) => (crest[i].H - h) / (t - crest[i].T);
                while (count > 1 && To(count - 1) <= To(count - 2)) count--;
                if (count > 0) slope = Max(0, To(count - 1));
                crest[count++] = (t, h);
                into[4 * (x + z * Coarse) + channel] = (byte)Min(255, MathF.Atan(slope) * (255 * 3 / MathF.PI));
            }
            return crest;
        }, _ => { });
    }
}
