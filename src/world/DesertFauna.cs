#nullable disable
using Godot;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class DesertFauna : LifeShapes
{
    // +Z is the nose, Y up. Give the wing roots, neck and leg segments their
    // own mesh so each member of a flock or herd can move independently.
    public static readonly Color WHITE = new Color("eadcc2");
    public static readonly Color SOOT = new Color("302725");
    public static readonly Color TAN = new Color("b99168");

    public void rounded(Vector3 center, Vector3 size, Color hue) => rounded(center, size, hue, 0.0);
    public void rounded(Vector3 center, Vector3 size, Color hue, double tilt)
    {
        Vector3[] last = Array.Empty<Vector3>();
        for (int j = 0; j < 9; j++)
        {
            Vector3[] ring = Array.Empty<Vector3>();
            double a = Math.PI * (j / 8.0 - .5);
            for (int k = 0; k < 14; k++)
            {
                double r = Math.Cos(a);
                Vector3 v = new Vector3((float)(r * Math.Cos(Math.Tau * k / 14.0)), (float)Math.Sin(a), (float)(r * Math.Sin(Math.Tau * k / 14.0)));
                Append(ref ring, center + (size * v).Rotated(Vector3.Right, (float)tilt));
            }
            strip(last, ring, hue.Darkened((float)((8.0 - j) * .027)), true);
            last = ring;
        }
    }

    public void animals()
    {
        // A saddle of pale fur over dark stockings and a long black tail.
        rounded(Vector3.Zero, new Vector3(.217f, .298f, .639f), WHITE, -.035);
        rounded(new Vector3(0.0f, .02f, .354f), new Vector3(.225f, .32f, .28f), WHITE);
        rounded(new Vector3(0.0f, .023f, -.435f), new Vector3(.231f, .292f, .26f), WHITE);
        rounded(new Vector3(0.0f, -.186f, -.01f), new Vector3(.165f, .135f, .463f), new Color("ad805a"));
        foreach (double side in new double[] { -1.0, 1.0 })
        {
            rounded(new Vector3((float)(.135 * side), .016f, -.45f), new Vector3(.118f, .27f, .197f), WHITE);
            rounded(new Vector3((float)(.195 * side), -.12f, .374f), new Vector3(.052f, .136f, .082f), TAN);
            _pole(new Vector3((float)(.182 * side), -.134f, .373f), new Vector3((float)(.174 * side), -.166f, -.46f), .023, TAN);
        }
        _pole(new Vector3(0.0f, .123f, -.62f), new Vector3(0.0f, -.19f, -.821f), .021, TAN);
        rounded(new Vector3(0.0f, -.24f, -.834f), new Vector3(.039f, .124f, .037f), SOOT, .31);
        save("oryx");
        // Hinge at the base of the neck. Brow, nose stripe, cheek stripe and ears.
        rounded(new Vector3(0.0f, .17f, .102f), new Vector3(.148f, .326f, .16f), WHITE, .5);
        rounded(new Vector3(0.0f, .422f, .278f), new Vector3(.112f, .135f, .183f), WHITE, .32);
        rounded(new Vector3(0.0f, .352f, .41f), new Vector3(.085f, .079f, .166f), WHITE, .55);
        rounded(new Vector3(0.0f, .29f, .515f), new Vector3(.077f, .064f, .069f), SOOT);
        rounded(new Vector3(0.0f, .445f, .412f), new Vector3(.046f, .044f, .17f), SOOT, .58);
        foreach (double side in new double[] { -1.0, 1.0 })
        {
            Vector3 eye = new Vector3((float)(side * .104), .456f, .323f);
            rounded(eye, new Vector3(.018f, .025f, .021f), SOOT);
            _pole(eye, new Vector3((float)(side * .055), .277f, .506f), .018, SOOT);
            _pole(eye, new Vector3((float)(side * .093), .542f, .212f), .021, SOOT);
            Vector3 ear = new Vector3((float)(side * .07), .5f, .19f);
            _pole(ear, ear + new Vector3((float)(side * .096), .098f, -.083f), .035, TAN);
            Vector3 tip = new Vector3((float)(side * .073), .511f, .205f);
            for (int j = 0; j < 12; j++)
            {
                Vector3 next = tip + new Vector3((float)(side * .006), (float)(.069 - .002 * j), (float)(-.044 - .003 * j));
                _pole(tip, next, .029 - .002 * j, j % 2 != 0 ? SOOT : new Color("584136"));
                tip = next;
            }
        }
        save("neck");
        // Joint-to-joint unit lengths. Width remains independent of extension.
        rounded(new Vector3(0.0f, .37f, 0.0f), new Vector3(.078f, .48f, .087f), WHITE);
        _pole(Vector3.Up * .43f, Vector3.Up, .038, SOOT);
        save("upper");
        _pole(Vector3.Zero, Vector3.Up * .81f, .029, new Color("644532"));
        _pole(Vector3.Up * .8f, Vector3.Up, .029, WHITE);
        rounded(new Vector3(0.0f, .975f, .018f), new Vector3(.043f, .087f, .074f), SOOT);
        save("shin");
        rounded(Vector3.Zero, new Vector3(.077f, .077f, .248f), new Color("56483f"));
        rounded(new Vector3(0.0f, .043f, .173f), new Vector3(.065f, .062f, .093f), new Color("453a32"));
        _pole(new Vector3(0.0f, .042f, .238f), new Vector3(0.0f, .026f, .293f), .015, new Color("b5924a"));
        _quad(new Vector3(-.048f, 0.0f, -.09f), new Vector3(-.128f, .022f, -.38f), new Vector3(.128f, .022f, -.38f), new Vector3(.048f, 0.0f, -.09f), new Color("302a24"));
        save("bird");
        // Tapered primary feathers, with buff edges on the secondaries.
        for (int j = 0; j < 15; j++)
        {
            double f = j / 15.0;
            Vector3 @base = new Vector3((float)(.71 * f), (float)(.092 * Math.Sin(f * Math.PI)), (float)(.08 - .17 * f * f));
            Vector3 next = new Vector3((float)(.71 * (j + 1) / 15.0), (float)(.092 * Math.Sin((j + 1) * Math.PI / 15.0)), (float)(.08 - .17 * Math.Pow((j + 1) / 15.0, 2.0)));
            Vector3 @long = new Vector3((float)(.07 + .147 * f), -.071f, (float)(-.31 + .138 * f));
            Color edge = j >= 9 ? new Color("2b2726") : new Color("7c6853");
            _quad(@base, next, next + @long * .78f, @base + @long * .78f, edge);
            _quad(@base + @long * .78f, next + @long * .78f, next + @long, @base + @long * .97f, SOOT);
        }
        save("wing");
    }
}
