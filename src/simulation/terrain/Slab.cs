using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>Fine ground for a place whose rock or paving a wheel has to feel.
/// Four samples per metre over 512 m, from tools/slabs.py. Match slab_uv() in
/// surface.gdshaderinc.</summary>
internal sealed class Slab
{
    internal const int Side = 2048, PerMetre = 4;
    private const double Span = (Side - 1.0) / PerMetre, Pitch = 1.0 / PerMetre;
    // A rise of 1.6 to 1 across one cell, in the units of the survey.
    private const int Upright = 512 * 8 / 5 / PerMetre;
    internal static readonly Slab Whetstone = new("slickrock", -1728, 764);
    // In the order of the texture layers.
    internal static readonly Slab[] All = [Whetstone];

    private readonly double _x, _z;
    // The ground a wheel meets, with boulders, in 512ths of a metre less 64.
    // Boulders are models standing on the drawn ground, so the mesh leaves them out.
    private readonly ushort[] _felt = new ushort[Side * Side], _drawn = new ushort[Side * Side];
    private readonly byte[] _rock = new byte[Side * Side];

    private Slab(string name, double x, double z)
    {
        (_x, _z) = (x, z);
        var data = TerrainField.Read(name, Side * Side * 4);
        for (int i = 0, n = 0; i < _rock.Length; i++, n += 4)
        {
            _drawn[i] = (ushort)(data[n] | data[n + 1] << 8);
            _felt[i] = (ushort)(_drawn[i] + data[n + 3] * 8);
            _rock[i] = data[n + 2];
        }
    }

    internal static Slab? At(double x, double z)
    {
        foreach (var slab in All)
            if (x >= slab._x && z >= slab._z && x < slab._x + Span && z < slab._z + Span) return slab;
        return null;
    }

    internal double Rise(double x, double z)
    {
        var (n, f, g) = Cell(x, z);
        return Mix(Mix(_felt[n], _felt[n + 1], f), Mix(_felt[n + Side], _felt[n + Side + 1], f), g) / 512 - 64;
    }

    /// <summary>The height of a boulder above the ground it stands on.</summary>
    internal double Boulder(double x, double z)
    {
        var (n, f, g) = Cell(x, z);
        double Lift(int i) => _felt[i] - _drawn[i];
        return Mix(Mix(Lift(n), Lift(n + 1), f), Mix(Lift(n + Side), Lift(n + Side + 1), f), g) / 512;
    }

    /// <summary>The share of bare rock, from 0 to 1.</summary>
    internal double Rock(double x, double z)
    {
        var (n, f, g) = Cell(x, z);
        return Mix(Mix(_rock[n], _rock[n + 1], f), Mix(_rock[n + Side], _rock[n + Side + 1], f), g) / 255;
    }

    /// <summary>A fin or a tall boulder against the side of a machine. Anything
    /// lower than its middle, and any slope a tire can stand on, is ground.</summary>
    internal static void Contact(TerrainField field, ref World.SurfaceProbe probe)
    {
        Vector3 p = probe.Center, reach = probe.Extent;
        if (At(p.X, p.Z) is not { } slab) return;
        var (low, _, _) = slab.Cell(Max(slab._x, p.X - reach.X), Max(slab._z, p.Z - reach.Z));
        var (high, _, _) = slab.Cell(Min(slab._x + Span, p.X + reach.X), Min(slab._z + Span, p.Z + reach.Z));
        int left = low % Side, right = Min(high % Side, Side - 2);
        var felt = slab._felt;
        for (int row = low / Side; row <= Min(high / Side, Side - 2); row++)
            for (int i = left, n = row * Side + left; i <= right; i++, n++)
            {
                int a = felt[n], b = felt[n + 1], c = felt[n + Side], d = felt[n + Side + 1];
                if (Max(Max(a, b), Max(c, d)) - Min(Min(a, b), Min(c, d)) < Upright) continue;
                Vector3 Corner(int dx, int dz)
                {
                    double x = slab._x + (i + dx) * Pitch, z = slab._z + (row + dz) * Pitch;
                    return new((float)x, (float)field.Base(x, z), (float)z);
                }
                Vector3 nw = Corner(0, 0), ne = Corner(1, 0), sw = Corner(0, 1), se = Corner(1, 1);
                if (Max(Max(nw.Y, ne.Y), Max(sw.Y, se.Y)) < p.Y + .15) continue;
                probe.Face(nw, sw, ne);
                probe.Face(ne, sw, se);
            }
    }

    private (int N, double F, double G) Cell(double x, double z)
    {
        double u = (x - _x) * PerMetre, v = (z - _z) * PerMetre;
        int i = (int)u, j = (int)v;
        return (i + j * Side, u - i, v - j);
    }

    internal static Godot.Collections.Array<Image> HeightImages() => new(All.Select(slab =>
    {
        var data = new byte[Side * Side * 2];
        Buffer.BlockCopy(slab._drawn, 0, data, 0, data.Length);
        return Image.CreateFromData(Side, Side, false, Image.Format.R16, data);
    }));

    /// <summary>The normal of the finished ground, its bare rock and the open sky
    /// over it, for lighting each pixel.</summary>
    internal Image Light(TerrainField field)
    {
        const int wide = Side + 2;
        var height = new float[wide * wide];
        Parallel.For(0, wide, row =>
        {
            double z = _z + (row - 1.0) / PerMetre;
            for (int i = 0, at = row * wide; i < wide; i++)
                height[at + i] = (float)field.Drawn(_x + (i - 1.0) / PerMetre, z);
        });
        // Hollows see less sky. Compare each point with the ground around it.
        var near = Around(height, wide, 3);
        var far = Around(height, wide, 14);
        var data = new byte[Side * Side * 4];
        Parallel.For(0, Side, row =>
        {
            for (int i = 0, at = row * Side * 4, n = (row + 1) * wide + 1; i < Side; i++, at += 4, n++)
            {
                float x = (height[n - 1] - height[n + 1]) * PerMetre / 2, z = (height[n - wide] - height[n + wide]) * PerMetre / 2;
                float scale = 127.5f / MathF.Sqrt(1 + x * x + z * z);
                data[at] = (byte)(128 + x * scale);
                data[at + 1] = (byte)(128 + z * scale);
                data[at + 2] = _rock[row * Side + i];
                float shut = 1.5f * Max(0, near[n] - height[n]) + .30f * Max(0, far[n] - height[n]);
                data[at + 3] = (byte)(255 / (1 + shut));
            }
        });
        var image = Image.CreateFromData(Side, Side, false, Image.Format.Rgba8, data);
        image.GenerateMipmaps();
        return image;
    }

    // The mean height of a square around every sample, two passes for a round fall-off.
    private static float[] Around(float[] source, int wide, int reach)
    {
        var from = source;
        for (int pass = 0; pass < 4; pass++)
        {
            int step = pass % 2 == 0 ? 1 : wide, line = pass % 2 == 0 ? wide : 1;
            var read = from;
            var into = new float[source.Length];
            Parallel.For(0, wide, row =>
            {
                int start = row * line;
                float sum = 0;
                float At(int i) => read[start + Clamp(i, 0, wide - 1) * step];
                for (int i = -reach; i <= reach; i++) sum += At(i);
                for (int i = 0; i < wide; i++)
                {
                    into[start + i * step] = sum / (2 * reach + 1);
                    sum += At(i + reach + 1) - At(i - reach);
                }
            });
            from = into;
        }
        return from;
    }
}
