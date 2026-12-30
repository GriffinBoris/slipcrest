using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>Swell in closed form, from the long rollers outside to the sheet that
/// runs up the sand. Tires, sand, sound and every rider in a room read the same
/// crest from the shared clock, and swell.gdshaderinc repeats it. Nothing here
/// knows the map: a coast says how far a place is from its shore and how high the
/// sets are that reach it.</summary>
internal static class Swell
{
    /// <summary>One day of the sky. Every wave completes whole cycles in it.</summary>
    internal const double Period = 720;

    /// <summary>Metres above still water. Run is the way left to the shore along the
    /// path of the waves, Side the place along their crests, Height the biggest
    /// wave of a set where it breaks, all in metres. Spill is the share of white
    /// water, from 0 to 1.</summary>
    internal static double Level(double run, double side, double depth, double height, double seconds, out double spill)
    {
        double t = seconds % Period * (Tau / Period);
        // Waves slow down and close up as the bottom rises. A front is never quite
        // straight, so it breaks at one end first.
        double q = run > 0 ? Sqrt(run + 60) : 7.746 + .06455 * run;
        double p = 80 * t + 3.005 * q + .006 * side + .35 * Sin(.011 * side) + .25 * Sin(.019 * side + 1);
        // Eight waves make a set. Each keeps its own height all the way in, so a
        // rider can see the big one coming and wait for the lull behind it.
        double set = .62 + .38 * Sin(.125 * p + .9 * Sin(.0047 * side) + .6 * Sin(.0375 * p));
        double coming = height * set * Sqrt(Sqrt(3 / Clamp(depth, 1.5, 9)));
        // A wave can only be about as high as the water is deep. The rest breaks.
        double over = coming / (.02 + .78 * Max(0, depth));
        over *= over;
        over *= over;
        double broken = over / (1 + over), high = coming / Sqrt(Sqrt(1 + over));
        // Long and round outside, then a peak that leans on its front, then a bore.
        double lean = p - (.15 + .7 * broken) * (1 - Cos(p)), sharp = 1.2 + 1.9 * broken;
        double crest = Exp(sharp * (Cos(lean) - 1));
        double level = high * (crest - .535 + .0958 * sharp + .14 * Sin(105 * t + 3.945 * q + .013 * side + 2.1));
        level += Min(1, height) * Min(1, .15 + .41 * Max(0, depth)) *
            (.05 * Sin(244 * t + .388 * run + .248 * side) + .03 * Sin(356 * t + .904 * run - .387 * side));
        // What is left of it slides up the sand and drains back.
        level += coming * (.02 + .16 * crest) * (1 - Smooth(0, .4 + .35 * coming, Abs(depth)));
        double after = lean - Tau * Round(lean / Tau);
        // A shore too steep to break a wave takes the blow itself.
        broken += (1 - broken) * (1 - Smooth(2, 12, run));
        spill = broken * Smooth(-1.1, -.35, after) * Exp(-.55 * Max(0, after)) * (1 - Smooth(2.4, 3.14, after)) * Smooth(.05, .5, coming);
        return level;
    }
}
