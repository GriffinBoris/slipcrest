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
        Raven();
    }
}
