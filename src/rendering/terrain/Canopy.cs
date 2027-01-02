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
    // The widest crown, in metres.
    private const float Widest = 9;
    private readonly byte[] _map = new byte[Side * Side * 2];
    private readonly Image _staging = Image.CreateEmpty(Side, Side, false, Image.Format.Rg8);
    private ImageTexture? _texture;
    private Vector2 _origin;
    private bool _empty = true;

    internal void Survey(Vector2I center, Rubble? rubble)
    {
        _origin = (Vector2)(center * Size) - Vector2.One * (Side / Density / 2);
        Array.Clear(_map);
        if (!Stamp(new(0, 0, Side, Side), rubble))
        {
            if (!_empty) Bind("canopy_window", Vector3.Zero);
            _empty = true;
            return;
        }
        Upload();
        if (_empty) Bind("canopy", _texture!);
        Bind("canopy_window", new Vector3(_origin.X, _origin.Y, (float)Density / Side));
        _empty = false;
    }

    /// <summary>Lay the shade anew where a tree broke or has grown back.</summary>
    internal void Renew(Vector2 at, Rubble? rubble)
    {
        var low = ((at - _origin - Vector2.One * Widest) * Density).Clamp(Vector2.Zero, Vector2.One * Side);
        var high = ((at - _origin + Vector2.One * Widest) * Density).Clamp(Vector2.Zero, Vector2.One * Side);
        var part = new Rect2I((Vector2I)low, (Vector2I)(high - low));
        if (_empty || !part.HasArea()) return;
        for (int y = part.Position.Y; y < part.End.Y; y++) Array.Clear(_map, (y * Side + part.Position.X) * 2, part.Size.X * 2);
        Stamp(part, rubble);
        Upload();
    }

    private void Upload()
    {
        _staging.SetData(Side, Side, false, Image.Format.Rg8, _map);
        if (_texture == null) _texture = ImageTexture.CreateFromImage(_staging);
        else _texture.Update(_staging);
    }

    private void Bind(StringName key, Variant value)
    {
        foreach (var material in ground) material.SetShaderParameter(key, value);
    }

    // Stamp the crowns of all trees that reach into a part of the map, and say whether there are any.
    private bool Stamp(Rect2I part, Rubble? rubble)
    {
        var low = (Vector2I)((_origin + (Vector2)part.Position / Density - Vector2.One * Widest) / Size).Floor();
        var high = (Vector2I)((_origin + (Vector2)part.End / Density + Vector2.One * Widest) / Size).Floor();
        bool any = false;
        for (int z = low.Y; z <= high.Y; ++z)
            for (int x = low.X; x <= high.X; ++x)
                foreach (ref readonly var tree in Groundwork.Forest.At(new(x, z)))
                {
                    if (!Rubble.Stands(rubble, tree.Key)) continue;
                    Stamp((tree.Point - _origin) * Density - Vector2.One * .5f, tree, part);
                    any = true;
                }
        return any;
    }

    private void Stamp(Vector2 position, in CoastalForest.Tree tree, Rect2I part)
    {
        float spread = Density * tree.Width * (tree.Pine ? 4.65f : 5.14f);
        float inv = 1 / (spread * spread);
        int x0 = Max(part.Position.X, (int)(position.X - spread)), x1 = Min(part.End.X - 1, (int)(position.X + spread));
        int y0 = Max(part.Position.Y, (int)(position.Y - spread)), y1 = Min(part.End.Y - 1, (int)(position.Y + spread));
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
