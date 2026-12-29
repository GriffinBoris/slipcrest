using Godot;
using Slipcrest.Gameplay;

namespace Slipcrest.Runtime;

public partial class LifeShapes
{
    private void TrailMeshes()
    {
        // Front lettering, wood and metal fit a single surface. The posts
        // sample white texels in the unused last row of the sign atlas.
        var enamel = new StandardMaterial3D
        {
            VertexColorUseAsAlbedo = true, VertexColorIsSrgb = true,
            AlbedoTexture = GD.Load<Texture2D>("res://assets/sand/trail_boards.png"),
            TextureFilter = BaseMaterial3D.TextureFilterEnum.LinearWithMipmapsAnisotropic,
            Roughness = .61f, CullMode = BaseMaterial3D.CullModeEnum.Disabled
        };
        for (int id = 0; id < SundialTrail.All.Length; id++)
        {
            batch.SetUV(new Vector2(.5f, .94f));
            for (int side = -1; side <= 1; side += 2)
            {
                float x = side * 1.16f;
                block(new(x, .64f, .11f), new(.12f, 3.15f, .14f), new Color("70503a"));
                block(new(x, .91f, .11f), new(.124f, .125f, .143f), new Color("ff7033"));
                block(new(x, 1.05f, .11f), new(.124f, .084f, .143f), new Color("f4e6c6"));
                block(new(x, 1.85f, .2f), new(.145f, .6f, .04f), IRON);
            }
            block(new(0, 1.85f, .02f), new(3.55f, .888f, .073f), new Color("485557"));
            block(new(0, 1.47f, .075f), new(3.31f, .055f, .031f), IRON);
            block(new(0, 2.23f, .075f), new(3.31f, .055f, .031f), IRON);
            Vector2 upper = new(.5f * (id % 2), .125f * (id / 2));
            batch.SetColor(Colors.White);
            void Corner(int col, int row)
            {
                batch.SetUV(upper + new Vector2((.010f + .98f * col) * .5f, (.035f + .93f * row) * .125f));
                batch.AddVertex(new(1.77f - 3.54f * col, 2.29f - .88f * row, -.021f));
            }
            Corner(0, 0); Corner(1, 0); Corner(1, 1);
            Corner(0, 0); Corner(1, 1); Corner(0, 1);
            save(Trailside.Boards[id], enamel);
        }
        block(new(0, .43f, 0), new(.092f, 1.92f, .094f), new Color("80664c"));
        block(new(0, .77f, 0), new(.101f, .148f, .101f), new Color("fe6b26"));
        block(new(0, 1.133f, 0), new(.24f, .39f, .125f), new Color("25373c"));
        block(new(0, 1.281f, 0), new(.245f, .073f, .13f), new Color("f9eac5"));
        for (int side = -1; side <= 1; side += 2)
        {
            float z = side * .065f;
            for (int hand = -1; hand <= 1; hand += 2)
            {
                _quad(new(0, 1.21f, z), new(.092f * hand, 1.10f, z),
                      new(.092f * hand, 1.005f, z), new(0, 1.114f, z), new Color("ff6421"));
            }
        }
        save("marker");
        for (int kind = 0; kind < 3; kind++)
        {
            FallenRock(kind);
            save(Trailside.Rocks[kind], rock);
        }
    }

    // A jointed block with a split shoulder and an inclined crown. Each
    // outcrop has its own silhouette, with irregular bevels at fracture lines.
    private void FallenRock(int kind)
    {
        const int sides = 9;
        Vector3[] last = [];
        foreach (var (y, extent, tint) in new[] { (-.65f,.74f,.47f), (.03f,1f,.69f),
            (.41f,.94f,.85f), (.48f,.87f,.68f), (.54f,.91f,.88f), (.84f,.74f,.91f),
            (.96f,.63f,.97f) })
        {
            var ring = new Vector3[sides];
            for (int i = 0; i < sides; i++)
            {
                float angle = i * Mathf.Tau / sides + .61f * kind;
                var v = Vector2.FromAngle(angle);
                float edge = 1 + .146f * Mathf.Sin(3 * angle + 2 * kind) + .077f * Mathf.Cos(4 * angle + y * 2);
                var q = v * extent * edge;
                float top = .18f * q.X - .14f * q.Y + .055f * Mathf.Sin(2.3f * angle + kind) * extent;
                ring[i] = new(q.X - .16f * y, y + top, q.Y * (.74f + .094f * kind));
            }
            strip(last, ring, new Color(tint, tint, tint));
            last = ring;
        }
        batch.SetColor(Colors.White);
        for (int i = 0; i < sides; i++)
        {
            batch.AddVertex(last[i]);
            batch.AddVertex(last[(i + 1) % sides]);
            batch.AddVertex(new(-.16f, 1, 0));
        }
    }
}
