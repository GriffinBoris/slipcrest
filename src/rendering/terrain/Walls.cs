using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;

namespace Slipcrest.Rendering.Terrain;

/// <summary>The rings of the ground grow coarser with the distance, until a bench of a quarry or the
/// rim of a canyon falls between two of their points. Ground like that is laid out once in tiles that
/// stay fine however far away they are, and ground.gdshader leaves the rings out where a tile lies.</summary>
internal static class Walls
{
    // A tile spans whole cells of every ring up to its own width, so that both share its border.
    private const int Tile = 80, Half = 51, Wide = 2 * Half, Cells = 32, Block = 2;
    private const float Pitch = (float)Tile / Cells;
    // The skirt hangs below a border that a tile shares with the rings, where a gap could open.
    private const float Skirt = 10;
    // Added to the middle of its tile, this tells the shader that a point has its place already.
    private const float Mark = 10000;
    private static readonly Lazy<bool[]> Rough = new(Find);
    private static readonly Lazy<Image> Faces = new(Island.SheetBrinkImage);
    private static readonly Lazy<ImporterMesh[]> Pieces = new(Lay);
    private static List<ArrayMesh>? _blocks;

    /// <summary>Lays out the tiles ahead of time, off the main thread.</summary>
    internal static void Prepare() => _ = Pieces.Value;

    /// <summary>One for each tile that has an edge the rings would cut off.</summary>
    internal static Image Map() => Image.CreateFromData(Wide, Wide, false, Image.Format.R8, [.. Rough.Value.Select(rough => (byte)(rough ? 255 : 0))]);

    internal static Image Brinks() => (Image)Faces.Value.Duplicate();

    private static bool[] Find()
    {
        // The rings run on under the border of a tile. No wall may stand so close to it that they
        // stick out at its foot.
        const int step = 5, per = Tile / step, row = Wide * per + 1, margin = 20 / step;
        var height = new float[row * row];
        Parallel.For(0, row, j =>
        {
            for (int i = 0; i < row; i++) height[i + j * row] = (float)Island.Height(step * i - Half * Tile, step * j - Half * Tile);
        });
        // How far a mesh with a point at every so many samples misses this one.
        float Missed(int i, int j, int every)
        {
            int x = i / every * every, z = j / every * every, right = Min(x + every, row - 1), below = Min(z + every, row - 1);
            float u = (i - x) / (float)every, v = (j - z) / (float)every;
            return Abs(height[i + j * row] - Mathf.Lerp(Mathf.Lerp(height[x + z * row], height[right + z * row], u), Mathf.Lerp(height[x + below * row], height[right + below * row], u), v));
        }
        var sheets = Island.Sheets;
        var rough = new bool[Wide * Wide];
        Parallel.For(0, rough.Length, tile =>
        {
            int left = tile % Wide * per, top = tile / Wide * per;
            float ten = 0, twenty = 0, high = 0, beside = 0;
            for (int j = Max(0, top - margin); j < Min(row, top + per + margin + 1); j++)
                for (int i = Max(0, left - margin); i < Min(row, left + per + margin + 1); i++)
                {
                    beside = Max(beside, Missed(i, j, 4));
                    if (i < left || j < top || i > left + per || j > top + per) continue;
                    (ten, twenty, high) = (Max(ten, Missed(i, j, 2)), Max(twenty, Missed(i, j, 4)), Max(high, height[i + j * row]));
                }
            var place = new Rect2((tile % Wide - Half) * Tile, (tile / Wide - Half) * Tile, Tile, Tile);
            // A heap or a jump that somebody built is small, and a rider knows its shape.
            bool dug = Array.Exists(sheets, sheet => sheet.Intersects(place));
            rough[tile] = high > 0 && (ten > (dug ? 1 : 2.5f) || twenty > 4.5f || beside > 6);
        });
        return rough;
    }

    /// <summary>Hangs every tile of the island under a view. A block of them that is out of sight is skipped.</summary>
    internal static void Surround(Runtime.GroundMesh ground, ShaderMaterial material)
    {
        foreach (var tiles in _blocks ??= [.. Pieces.Value.Select(piece => piece.GetMesh())])
            ground.AddChild(new MeshInstance3D
            {
                Mesh = tiles,
                Layers = ground.Layers,
                MaterialOverride = material,
                CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
                TopLevel = true
            });
    }

    private static ImporterMesh[] Lay()
    {
        var blocks = Enumerable.Range(0, Wide * Wide).Where(tile => Rough.Value[tile]).GroupBy(tile => (tile % Wide / Block, tile / Wide / Block)).Select(block => block.ToArray()).ToArray();
        var pieces = new ImporterMesh[blocks.Length];
        byte[] faces = Faces.Value.GetData();
        int across = Faces.Value.GetWidth();
        Parallel.For(0, blocks.Length, i => pieces[i] = Lay(blocks[i], faces, across));
        return pieces;
    }

    private static ImporterMesh Lay(int[] tiles, byte[] faces, int across)
    {
        const int row = Cells + 3;
        var points = new Vector3[tiles.Length * row * row];
        var normals = new Vector3[points.Length];
        var places = new Vector2[points.Length];
        var index = new List<int>();
        bool Smooth(int x, int z) => !Rough.Value[Clamp(x, 0, Wide - 1) + Clamp(z, 0, Wide - 1) * Wide];
        for (int k = 0, here = 0; k < tiles.Length; k++)
        {
            int left = tiles[k] % Wide, top = tiles[k] / Wide;
            var middle = new Vector2(left - Half + .5f, top - Half + .5f) * Tile;
            for (int j = 0; j < row; j++)
                for (int i = 0; i < row; i++, here++)
                {
                    int x = Clamp(i - 1, 0, Cells), z = Clamp(j - 1, 0, Cells);
                    int right = x == 0 ? -1 : x == Cells ? 1 : 0, below = z == 0 ? -1 : z == Cells ? 1 : 0;
                    // On a border with the rings a point keeps its place.
                    bool shared = Smooth(left + right, top) || Smooth(left, top + below) || Smooth(left + right, top + below);
                    var p = middle + new Vector2(x - Cells / 2, z - Cells / 2) * Pitch;
                    if (!shared) p = Settled(p, faces, across);
                    float high = (float)Island.Height(p.X, p.Y);
                    var grade = Grade(p, .5f * Pitch);
                    points[here] = new(p.X, high + Steps(p, grade.Length(), true) - (x == i - 1 && z == j - 1 ? 0 : shared ? Skirt : 0), p.Y);
                    normals[here] = new Vector3(-grade.X, 1, -grade.Y).Normalized();
                    places[here] = middle + new Vector2(Mark, Mark);
                    if (i > 0 && j > 0) index.AddRange([here - row - 1, here - row, here - 1, here - row, here, here - 1]);
                }
        }
        // From further off the card draws it with fewer points, as long as nobody can tell.
        var piece = new ImporterMesh();
        piece.AddSurface(Mesh.PrimitiveType.Triangles, Runtime.GroundMesh.Arrays(points, normals, places, [.. index]));
        piece.GenerateLods(60, 25, []);
        return piece;
    }

    private static Vector2 Grade(Vector2 p, float reach) => new Vector2(
        (float)(Island.Height(p.X + reach, p.Y) - Island.Height(p.X - reach, p.Y)),
        (float)(Island.Height(p.X, p.Y + reach) - Island.Height(p.X, p.Y - reach))) / (2 * reach);

    // What the beds of a wall add to the survey, as ledges() in relief.gdshaderinc draws it on a
    // mesh this wide. Most of it is the mean height of the steps.
    private static float Steps(Vector2 p, float slope, bool blurred)
    {
        if (slope < .3f || Island.Sheeted(p.X, p.Y)) return 0;
        float beds = Mathf.SmoothStep(.3f, .8f, (float)(Island.Share(p.X, p.Y, Soil.Lava) + Island.Share(p.X, p.Y, Soil.Sandstone))) * (1 - .7f * (float)Island.Wear(p.X, p.Y));
        if (beds <= 0) return 0;
        float steps = (float)TerrainField.Ledges(p.X, p.Y, beds);
        return blurred ? Mathf.Lerp(steps, 1.35f * beds * Mathf.SmoothStep(.8f, 1.6f, slope) * (1 - Mathf.SmoothStep(2.2f, 4.5f, slope)), Mathf.SmoothStep(1.3f, 3.2f, Pitch)) : steps;
    }

    // Onto the edge or the foot of a wall, as settled() in relief.gdshaderinc does for the rings.
    private static Vector2 Settled(Vector2 p, byte[] faces, int across)
    {
        if (Island.Sheeted(p.X, p.Y)) return Brink(p, faces, across);
        var grade = Grade(p, Pitch);
        float steep = grade.Length();
        if (steep < .35f) return p;
        var up = grade / steep;
        const float gap = Pitch / 3;
        float Bed(int i)
        {
            var at = p + gap * i * up;
            return (float)Island.Height(at.X, at.Y) + Steps(at, steep, false);
        }
        Vector3 edge = default, foot = default;
        float before = Bed(-4), here = Bed(-3);
        for (int i = -2; i < 5; i++)
        {
            float next = Bed(i), bend = (2 * here - before - next) / gap, weight = bend * bend * bend * bend;
            if (bend > 0) edge = new(edge.X + weight, edge.Y + weight * (i - 1), Max(edge.Z, bend));
            else foot = new(foot.X + weight, foot.Y + weight * (i - 1), Max(foot.Z, -bend));
            (before, here) = (here, next);
        }
        float on = edge.Y / Max(1e-6f, edge.X), under = foot.Y / Max(1e-6f, foot.X);
        float sharp = Mathf.SmoothStep(.5f, 1.2f, edge.Z), hard = Mathf.SmoothStep(.5f, 1.2f, foot.Z);
        return p + gap * (Abs(on) - 4 * sharp < Abs(under) - 4 * hard ? on * sharp : under * hard) * up;
    }

    private static Vector2 Brink(Vector2 p, byte[] faces, int across)
    {
        Island.Sheeted(p.X, p.Y, out double u, out double v);
        int at = 4 * ((int)u + (int)v * across);
        if (faces[at + 3] < 128) return p;
        var up = Vector2.FromAngle((faces[at + 2] / 255f - .5f) * Mathf.Tau);
        float behind = (faces[at] - 128) / 16f + .5f * new Vector2((float)(u % 1 - .5), (float)(v % 1 - .5)).Dot(up), thick = faces[at + 1] / 16f;
        if (behind > -.5f * Pitch && behind < .95f * Pitch) return p - behind * up;
        return thick > 0 && behind < 0 && behind > -1.95f * Pitch ? p - (behind + thick) * up : p;
    }
}
