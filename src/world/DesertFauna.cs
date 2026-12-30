#nullable disable
using Godot;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class DesertFauna : LifeShapes
{
    // +Z is the nose, Y up. Give the wing roots, neck and leg segments their
    // own mesh so each member of a flock or herd can move independently.
    public static readonly Color SOOT = new Color("302725");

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
        Oryx();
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
