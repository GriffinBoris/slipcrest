using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

/// <summary>Still water in metres: over the bed at a place, over the shallowest
/// bed a wave has passed on its way there, over the same twenty-four metres
/// farther out, and how steeply the bed comes up.</summary>
internal readonly record struct Shoal(double Depth, double Sill, double Pass, double Shelf);

/// <summary>The water a curling wave throws ahead of its crest: the height of its
/// middle and its thickness in metres, how fast it goes toward the shore and how fast
/// it falls.</summary>
internal readonly record struct Lip(double Level, double Thick, double Carry, double Drop);

/// <summary>Swell in closed form, from the long rollers outside through the wall
/// that curls over a bar to the sheet that runs up the sand. Tires, sand, sound and
/// every rider in a room read the same crest from the shared clock, and
/// swell.gdshaderinc repeats it. Nothing here knows the map: a coast says how far a
/// place is from its shore, what the bed is like and how high the sets come in.
/// Level is in metres above still water, Spill the share of white water from 0 to
/// 1, Carry how fast the water moves toward the shore and Shear how much faster it goes
/// one metre higher up, where white water rolls over itself.</summary>
internal readonly record struct Swell(double Level, double Spill, double Carry, double Shear)
{
    /// <summary>One day of the sky. Every wave completes whole cycles in it.</summary>
    internal const double Period = 720;
    /// <summary>The Shear of a big wave that is all white.</summary>
    internal const double Rolling = 4.5;

    // A wave over a bed. Coming is its height out of the last deep water and High
    // what the water here can hold of it. It begins to break where Over, their
    // ratio in the end, passes one. Curl says whether it throws its lip then.
    private readonly record struct Crest(double Coming, double High, double Over, double Curl)
    {
        /// <summary>How far the lip has fallen, from 0 to 1 where it lands.</summary>
        internal double Fall => Clamp((Over - 1) / .19, 0, 1);
        /// <summary>How much of the wall still stands hollow behind it.</summary>
        internal double Wall => Curl * (1 - Smooth(1.3, 1.6, Over));
    }

    private static double Limit(double wave, double most)
    {
        double x = wave / most;
        x *= x; x *= x; x *= x;
        return wave / Sqrt(Sqrt(Sqrt(1 + x)));
    }

    // Waves grow as they slow down. About as high as the water is deep they break,
    // on a gentle bed by crumbling and on a steep one by throwing the crest ahead.
    // A front belongs to the crest behind it, which lies this far away over a bed that
    // is deeper by the slope.
    private static Crest Shoaled(double wave, double height, in Shoal bed, double ahead)
    {
        double rise = bed.Shelf * Clamp(ahead, -height, 2 * height), deep = Min(bed.Sill, bed.Depth + .6) + rise, pass = bed.Pass + rise;
        double holds = .02 + .78 * Max(0, deep);
        double coming = Limit(wave * Sqrt(Sqrt(Clamp(1.28 * height / Max(.1, deep), .3, 1.6))), .02 + .78 * Max(0, pass));
        return new(coming, Limit(coming, holds), coming / holds,
            Smooth(.3, .48, 12.49 * bed.Shelf / Sqrt(Max(.01, coming))) * Smooth(1.2, 2.2, coming));
    }

    // The phase of the waves, zero on a crest and growing behind it, its slope on
    // the way out and the share of the biggest wave that this one has. Waves close up
    // as the bottom rises. A front comes in a little aslant and is never quite straight
    // or even, so it breaks at one place first. Eight waves make a set. Each keeps its own height all the way in, so a
    // rider can see the big one coming and wait for the lull behind it.
    private static (double Phase, double Pace, double Way, double Share) Roll(double run, double side, double t)
    {
        double q = run > 0 ? Sqrt(run + 40) : 6.3246 + .0790569 * run;
        double p = 72 * t + 1.9 * q + .02 * side + .35 * Sin(.011 * side) + .25 * Sin(.019 * side + 1);
        return (p, run > 0 ? .95 / q : .1502, q, .55 + .4 * Sin(.125 * p + .9 * Sin(.0047 * side) + .6 * Sin(p / 24)) + .05 * Sin(.375 * p + .05 * side));
    }

    // The middle of a bell of this sharpness over a whole wave.
    private static double Mean(double sharp) => 1 / Sqrt(Tau * (sharp - .25));

    /// <summary>Run is the way left to the shore along the path of the waves, Side the
    /// place along their crests and Height the biggest wave of a set outside, all in
    /// metres.</summary>
    internal static Swell At(double run, double side, in Shoal bed, double height, double seconds)
    {
        double t = seconds % Period * (Tau / Period), depth = bed.Depth;
        var (p, k, q, share) = Roll(run, side, t);
        double a = p - Tau * Round(p / Tau);
        // Two waves meet in the trough, where neither sees farther than the place itself.
        var wave = Shoaled(height * share, height, bed, -a / k * (1 - Smooth(2, 3, Abs(a))));
        double high = wave.High, broken = Smooth(.85, 1.15, wave.Over);
        // Long and round outside, then a wall that rises out of the trough before the
        // crest, then a bore.
        double width = k * high * Mix(Mix(1.5, .8, wave.Curl), .34, wave.Wall) + 1e-6;
        double back = 1.2 + 1.9 * broken, front = 1.2 * Pow(Clamp(1 / (width * width), 1.2, 120) / 1.2, Smooth(.4, 1, wave.Over));
        double foot = Exp(-2 * back), toe = Exp(-2 * front), rise = (1 - foot) / (1 - toe);
        double crest = a < 0 ? foot + rise * (Exp(front * (Cos(a) - 1)) - toe) : Exp(back * (Cos(a) - 1));
        double body = high * (crest - .5 * (Mean(back) + foot + rise * (Mean(front) - toe)));
        // What is left of it slides up the sand and drains back.
        double wash = wave.Coming * (1 - Smooth(0, .4 + .35 * wave.Coming, Abs(depth)));
        double level = body + wash * (.02 + .16 * crest) + .14 * Min(1.5, high) * Sin(95 * t + 2.5 * q + .013 * side + 2.1);
        level += Min(1, height) * Min(1, .15 + .41 * Max(0, depth)) *
            (.05 * Sin(244 * t + .388 * run + .248 * side) + .03 * Sin(356 * t + .904 * run - .387 * side));
        // Crumbling water is white from the first. A thrown lip turns it white where it
        // lands. A shore too steep to break a wave takes the blow itself.
        double white = Mix(Smooth(.95, 1.2, wave.Over), Smooth(1.16, 1.28, wave.Over), wave.Curl);
        white += (1 - white) * (1 - Smooth(2, 12, run));
        double lap = width + .6 * k;
        double spill = white * Smooth(-2.2 * lap, -.6 * lap, a) * Exp(-.55 * Max(0, a)) * (1 - Smooth(2.4, 3.14, a)) * Smooth(.05, .5, wave.Coming);
        // The water under a crest goes along with it and comes back in the trough.
        double pace = .62832 / k, lift = body + .16 * wash * (crest - .3);
        double carry = Clamp(pace * lift / Max(.3, depth + lift), -.6 * pace, .9 * pace);
        double heavy = spill * Smooth(.4, 2, high);
        return new(level, spill, Mix(carry, .85 * pace, heavy), Rolling * heavy);
    }

    /// <summary>The lip over this place. The crest it came from lies farther out, over
    /// deeper water. Every drop of it flies on from there and falls freely, so the
    /// sheet hangs in a parabola that ends four fifths of the height of the wave
    /// ahead, where the trough stops it.</summary>
    internal static Lip Thrown(double run, double side, in Shoal bed, double height, double seconds)
    {
        var (p, k, _, share) = Roll(run, side, seconds % Period * (Tau / Period));
        double ahead = (Tau * Round(p / Tau) - p) / k;
        if (ahead < 0 || ahead > height) return default;
        var wave = Shoaled(height * share, height, bed, ahead);
        double high = wave.High, far = ahead / (.8 * high), left = wave.Wall;
        if (far >= wave.Fall || left <= 0) return default;
        double thick = high * Mix(.16, .05, far) * left, time = Sqrt(2 * high / 9.81);
        return new(high * (.85 - far * far) - .5 * thick, thick, .62832 / k + .8 * high / time, 2 * high * far / time);
    }
}
