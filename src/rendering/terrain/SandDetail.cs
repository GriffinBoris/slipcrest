using Godot;

namespace Slipcrest.Rendering.Terrain;

/// <summary>
/// Cache the invariant vertices of the stochastic colour and erosion fields.
/// R is value noise, GB is the simplex gradient, A is a second mineral offset.
/// The camera, active survey and deformed height never enter this table.
/// </summary>
public partial class SandDetail : RefCounted
{
    private const int Side = 1024;

    private static float Grain(int x, int y)
    {
        uint n = ((uint)x * 2891336453u) ^ ((uint)y * 747796405u);
        n = ((n >> 16) ^ n) * 2246822519u;
        n = ((n >> 13) ^ n) * 3266489917u;
        return ((n >> 16) ^ n) * 2.3283064e-10f;
    }

    public static ImageTexture CreateTable()
    {
        using var image = TableImage();
        return ImageTexture.CreateFromImage(image);
    }

    internal static Image TableImage()
    {
        var pixels = new byte[Side * Side * 4];
        Parallel.For(0, Side, new ParallelOptions { MaxDegreeOfParallelism = 4 }, row =>
        {
            int y = row - Side / 2;
            for (int i = 0; i < Side; ++i)
            {
                int x = i - Side / 2, k = (row * Side + i) * 4;
                float shade = Grain(x, y);
                var (s, c) = MathF.SinCos(shade * MathF.Tau);
                pixels[k] = (byte)MathF.Round(255 * shade);
                pixels[k + 1] = (byte)MathF.Round(127.5f * (1 + c));
                pixels[k + 2] = (byte)MathF.Round(127.5f * (1 + s));
                pixels[k + 3] = (byte)MathF.Round(255 * Grain(x + 197, y + 197));
            }
        });
        return Image.CreateFromData(Side, Side, false, Image.Format.Rgba8, pixels);
    }
}
