#nullable disable
using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class ContactBed : RefCounted
{
    // Tire-sized features are fixed in metres. This data is independent of the
    // rendering device, detail settings and rider order. See contact.gdshaderinc.
    public const int GRAVEL = 0;
    public const int CLAY = 1;
    public const int CRUST = 2;
    public const int SCREE = 3;
    public const double PITCH = .000375;
    public static byte[] data = TerrainField.ContactData();
    public static ImageTexture texture = default;

    public static ImageTexture survey()
    {
        if (texture == null)
        {
            Image image = Image.CreateFromData(256, 256, false, Image.Format.Rgba8, data);
            image.GenerateMipmaps();
            texture = ImageTexture.CreateFromImage(image);
        }
        return texture;
    }

    public static double sample(double u, double v, int channel)
    {
        return TerrainField.ContactSample(u, v, channel);
    }

    public static double lift(double x, double z, double d, double pad, double mx, double salt)
    {
        return TerrainField.Lift(x, z, d, pad, mx, salt);
    }
}
