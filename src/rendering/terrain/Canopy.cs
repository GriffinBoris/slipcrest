using Godot;
using Slipcrest.World;
using static System.Math;
using static Slipcrest.World.CoastalForest;

namespace Slipcrest.Rendering.Terrain;

/// <summary>Low frequency skylight and crown density, in world metres.
/// A half-metre texel follows the same 32 m cells as the actual trees.
/// Time of day selects the projection in the shader, including during
/// pause and replay. The close shadow map still draws individual branches.</summary>
internal sealed class Canopy(params ShaderMaterial[] ground)
{
    private const int Density = 2, Side = Size * Density * 8;
    private readonly byte[] _map = new byte[Side * Side * 2];
    private readonly Image _staging = Image.CreateEmpty(Side, Side, false, Image.Format.Rg8);
    private ImageTexture? _texture;
    private bool _empty = true;

    internal void Survey(Vector2I center)
    {
        var origin = (Vector2)(center * Size) - Vector2.One * (Side / Density / 2);
        Array.Clear(_map);
        bool empty = true;
        for (int z = center.Y - 5; z <= center.Y + 4; ++z)
            for (int x = center.X - 5; x <= center.X + 4; ++x)
                foreach (ref readonly var tree in Groundwork.Forest.At(new(x, z)))
                {
                    Stamp((tree.Point - origin) * Density - Vector2.One * .5f, tree);
                    empty = false;
                }
        if (empty)
        {
            if (!_empty) Bind("canopy_window", Vector3.Zero);
            _empty = true;
            return;
        }
        _staging.SetData(Side, Side, false, Image.Format.Rg8, _map);
        if (_texture == null)
        {
            _texture = ImageTexture.CreateFromImage(_staging);
            Bind("canopy", _texture);
        }
        else _texture.Update(_staging);
        Bind("canopy_window", new Vector3(origin.X, origin.Y, (float)Density / Side));
        _empty = false;
    }

    private void Bind(StringName key, Variant value)
    {
        foreach (var material in ground) material.SetShaderParameter(key, value);
    }

    private void Stamp(Vector2 position, in CoastalForest.Tree tree)
    {
        float spread = Density * tree.Width * (tree.Pine ? 4.65f : 5.14f);
        float inv = 1 / (spread * spread);
        int x0 = Max(0, (int)(position.X - spread)), x1 = Min(Side - 1, (int)(position.X + spread));
        int y0 = Max(0, (int)(position.Y - spread)), y1 = Min(Side - 1, (int)(position.Y + spread));
        for (int y = y0; y <= y1; ++y)
        {
            float row = (y - position.Y) * (y - position.Y);
            int index = (y * Side + x0) * 2;
            for (int x = x0; x <= x1; ++x, index += 2)
            {
                float d = (row + (x - position.X) * (x - position.X)) * inv;
                if (d >= 1) continue;
                float sky = (1 - d) * (1 - d);
                float root = Max(0, 1 - 14 * d);
                int ambient = (int)(sky * 104 + root * root * 147);
                int crown = (int)(sky * 223);
                _map[index] = (byte)Min(255, _map[index] + ambient);
                _map[index + 1] = (byte)Min(255, _map[index + 1] + crown);
            }
        }
    }
}
