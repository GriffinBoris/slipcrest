using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

// Soil does not hold on a steep slope. The survey is changed once, as it loads, so
// grip, sound, plants, the map and the picture all find the same rock there.
internal static partial class Island
{
    private const int Block = 16, Blocks = Coarse / Block;

    /// <summary>Lays rock bare above about 35 degrees, with scree below it. Loose
    /// stones hold a little longer. Sand keeps its own slip faces and only gives way
    /// to a wall.</summary>
    private static byte[] Bare(byte[] shares)
    {
        var kind = Kinds(shares);
        // Workers must not touch a static field here: they would wait for this very
        // initializer.
        byte[] relief = Relief, tints = Tints, states = States;
        int High(int at) => relief[at] | relief[at + 1] << 8;
        Parallel.For(1, Coarse - 1, row =>
        {
            for (int i = row * Coarse + 1; i < (row + 1) * Coarse - 1; i++)
            {
                var share = shares.AsSpan(8 * i, 8);
                int soil = share[(int)Soil.Turf] + share[(int)Soil.Litter] + share[(int)Soil.Mud];
                if (soil + share[(int)Soil.Sand] + share[(int)Soil.Gravel] == 0) continue;
                int at = 2 * (i % Coarse * 2 + row * 2 * Fine);
                double gx = (High(at + 4) - High(at - 4)) / 1024.0, gz = (High(at + 4 * Fine) - High(at - 4 * Fine)) / 1024.0;
                double slope = Sqrt(gx * gx + gz * gz);
                if (slope < .54) continue;
                // A road cut into the slope keeps its soil.
                double kept = 1 - tints[4 * i + 3] / 255.0, rock = Smooth(.64, .82, slope) * kept;
                double scree = .7 * Smooth(.54, .66, slope) * (kept - rock), wall = Smooth(.95, 1.25, slope) * kept;
                double stripped = Smooth(.72, .92, slope) * kept;
                double sandstone = kind[i % Coarse / Block + row / Block * Blocks];
                var before = Pigment(share);
                int bare = (int)(share[(int)Soil.Gravel] * stripped + .5), stones = -bare;
                for (int k = 0; k <= (int)Soil.Mud; k++)
                {
                    int gone = (int)(share[k] * (k == 0 ? wall : rock) + .5), broken = k == 0 ? 0 : (int)(share[k] * scree + .5);
                    broken = Min(broken, share[k] - gone);
                    share[k] -= (byte)(gone + broken);
                    bare += gone;
                    stones += broken;
                }
                int red = (int)(bare * sandstone + .5);
                share[(int)Soil.Sandstone] += (byte)red;
                share[(int)Soil.Lava] += (byte)(bare - red);
                share[(int)Soil.Gravel] = (byte)(share[(int)Soil.Gravel] + stones);
                states[4 * i + 1] = (byte)(states[4 * i + 1] * (1 - rock));
                states[4 * i + 2] = (byte)(states[4 * i + 2] * (1 - Smooth(.60, .84, slope)));
                var after = Pigment(share);
                for (int c = 0; c < 3; c++)
                    tints[4 * i + c] = (byte)Clamp(tints[4 * i + c] * Pow(after[c] / before[c], .8 / 2.2), 0, 255);
            }
        });
        return shares;
    }

    // Which rock lies under a stretch of country, from the walls that show it: the
    // part of sandstone, against lava, spread to blocks that have neither.
    private static double[] Kinds(byte[] shares)
    {
        var red = new double[Blocks * Blocks];
        var all = new double[Blocks * Blocks];
        for (int i = 0; i < Coarse * Coarse; i++)
        {
            int block = i % Coarse / Block + i / Coarse / Block * Blocks;
            red[block] += shares[8 * i + (int)Soil.Sandstone];
            all[block] += shares[8 * i + (int)Soil.Sandstone] + shares[8 * i + (int)Soil.Lava];
        }
        // Each pass reaches one block further and leaves what is near in charge.
        for (int pass = 0; pass < 12; pass++)
        {
            double[] r = (double[])red.Clone(), a = (double[])all.Clone();
            for (int i = Blocks; i < Blocks * (Blocks - 1); i++)
            {
                red[i] += .02 * (r[i - 1] + r[i + 1] + r[i - Blocks] + r[i + Blocks]);
                all[i] += .02 * (a[i - 1] + a[i + 1] + a[i - Blocks] + a[i + Blocks]);
            }
        }
        for (int i = 0; i < red.Length; i++) red[i] = all[i] > 0 ? red[i] / all[i] : 0;
        return red;
    }

    private static double[] Pigment(ReadOnlySpan<byte> share)
    {
        double[] sum = [.01, .01, .01];
        for (int k = 0; k < 8; k++)
            for (int c = 0; c < 3; c++) sum[c] += share[k] * Pigments[3 * k + c];
        return sum;
    }

    // As PIGMENT in shaders/ground.gdshader.
    private static ReadOnlySpan<double> Pigments =>
    [
        .62, .38, .17, .231, .183, .054, .060, .056, .022, .076, .051, .026,
        .030, .025, .022, .591, .280, .132, .723, .669, .614, .107, .081, .051
    ];
}
