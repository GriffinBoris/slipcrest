#nullable disable
using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class ContactBed : RefCounted
{
    // Tire-sized features are fixed in metres. This data is independent of the
    // rendering device, detail settings and rider order. See contact.gdshaderinc.
    private static ImageTexture texture;

    public static ImageTexture survey()
    {
        if (texture == null)
        {
            using var image = Image.CreateFromData(256, 256, false, Image.Format.Rgba8, TerrainField.ContactData());
            image.GenerateMipmaps();
            texture = ImageTexture.CreateFromImage(image);
        }
        return texture;
    }
}
