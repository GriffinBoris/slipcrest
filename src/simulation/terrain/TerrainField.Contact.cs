using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

// Tire-sized relief. The three linear channels use the same half-texel
// offset and wrap as contact.gdshaderinc, even across negative coordinates.
public partial class TerrainField
{
    private const int Gravel = 0, Crust = 1, Scree = 2;
    private static readonly byte[] Contacts = Read("contact", 256 * 256 * 3);

    public static byte[] ContactData() => Contacts;

    public static double ContactSample(double u, double v, int channel)
    {
        double x = u * 256 - .5, z = v * 256 - .5;
        int i = (int)Floor(x), j = (int)Floor(z);
        int l = (i & 255) * 3 + channel, r = ((i + 1) & 255) * 3 + channel;
        int a = (j & 255) * 768, b = ((j + 1) & 255) * 768;
        return (Mix(Mix(Contacts[a + l], Contacts[a + r], x - i), Mix(Contacts[b + l], Contacts[b + r], x - i), z - j) - 128) * .000375;
    }

    public static double Lift(double x, double z, double d, double pad, double salt)
    {
        if (pad + salt == 0 && d >= 5.4) return 0;
        int layer = Gravel;
        double cover, ore = 0, wear = 0, shoulder = 0, size = 3, toe = 0;
        if (salt > 0)
        {
            layer = Crust;
            cover = salt;
            size = 1.5;
        }
        else
        {
            cover = Max(1 - Smooth(2.8, 5.4, d), Smooth(.01, .81, pad));
            if (cover <= 0) return 0;
            ore = 1 - Smooth(49, 82, new Vector2((float)(x - 338), (float)(z - 370)).Length());
            wear = Max(.16 * pad, .71 * (1 - Smooth(.10, .71, Abs(d - 1.12))));
            shoulder = Smooth(2.36, 3.44, d) * (1 - Smooth(3.73, 5.4, d));
            toe = 1 - Smooth(.04, .39, Abs(d - 1.66));
        }
        double sx = Sin(.179 * x + .121 * z), sz = Cos(.203 * z - .082 * x);
        double bx = Sin(.863 * x - .439 * z + 1.84 * sz), bz = Sin(.531 * x + 1.017 * z + 1.57 * sx);
        double pocket = Sin(3.452 * x + 1.897 * z + 2.15 * bx + sz);
        double crown = Cos(3.971 * z - 2.37 * x + 2.26 * bz + sx);
        double w = Smooth(.12, .88, .5 + .27 * pocket + .21 * crown + .16 * bx + .12 * sz);
        int other = layer;
        if (layer == Gravel)
        {
            other = Scree;
            w = Mix(.032 + .58 * w, .42 + .56 * w, ore) * (1 - .65 * wear);
        }
        double a = ContactSample((x + .94 * sx + .144 * bx) / size, (z + .83 * sz + .127 * bz) / size, layer);
        double u = x + .65 * sz - .136 * bx, v = z + .73 * sx - .143 * bz;
        double inv = .847 / (other == Scree ? 2 : size);
        double b = ContactSample((.517 * u - .856 * v) * inv + .39, (.856 * u + .517 * v) * inv + .14, other);
        w = Smooth(.075, .925, w + (b - a) * 13 * w * (1 - w));
        double lens = .53 * pocket + .31 * crown + .16 * bx;
        double mass = layer == Crust ? .009 : .027 + .015 * ore + .018 * shoulder;
        double ridge = .022 * toe + .032 * shoulder;
        return cover * ((Mix(a, b, w) + lens * mass) * (1 - .69 * wear) + ridge * (.79 + .32 * bx + .27 * crown));
    }
}
