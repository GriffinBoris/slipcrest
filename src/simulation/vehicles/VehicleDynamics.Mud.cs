using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

/// <summary>What mud does to a tire, in one place for both ways of driving. It is a
/// film of slurry over a sticky body. The film is slippery. The body yields under a
/// wheel for as long as that stands on it, holds back what moves through it and heaps
/// up before what is pushed sideways.</summary>
public partial class VehicleDynamics
{
    // Friction of a clogged tread on the film, sideways as well as ahead. Then what
    // lugs gain that turn fast enough to throw the clay out and reach the ground
    // under it.
    private const double Film = .33, Lugs = .7;
    // What the body holds back a tire with that is buried one radius deep, and what
    // it pushes against its flank with, as shares of what the tire carries at rest.
    private const double Stick = 2.2, Flank = 4;
    // How deep a wheel can stand in it, in radii.
    internal const double Swallow = .6;

    // Standing water washes part of the slurry off the bed.
    private static double Slurry(Wash wash) => wash.Mud * (1 - .5 * Smooth(.04, .3, wash.Depth));

    // The share of its weight at rest with which mud holds on to a tire that is pulled out.
    private static double Cling(Tire w, double mud) => .5 * mud * Smooth(0, .05, w.sink);

    // Whoever spins long enough gets down to where the lugs find hold. The faster they
    // stir it on the spot, the thinner the mud between them and that ground.
    private static double Bite(Tire w, double along, double foot, double bottom)
    {
        double rim = Abs(w.speed) * w.radius;
        double stirred = Smooth(6, 18, rim - Abs(along)) * (1 - Smooth(.5, 4, Abs(along)));
        return Film + Lugs * Smooth(2, 9, rim) * Smooth(.2, .9, foot / bottom) * (1 - .4 * stirred);
    }

    // The body takes hold of the buried part of a tire. It creeps, so it gives way to
    // any push, only slowly. What it does to the flank grows with the mud the tire has
    // heaped up there. So a front wheel steers by the wall of its own rut, and a slide
    // begins easily and dies on what it has piled up. All of it depends on how deep the
    // tire is, not on how hard it is pressed down at the moment, or a machine that
    // brakes in mud would dive ever deeper on its nose. So its load counts up to what
    // it carries at rest.
    private static (double Ahead, double Left) Mire(Tire w, double mud, double along, double side, double load)
    {
        double deep = w.sink / w.radius, held = mud * load;
        double drag = Stick * deep * deep + .005 * Max(0, Abs(along) - 4);
        double wall = Flank * deep * Sqrt(deep) * (.5 + .7 * w.caught);
        return (-held * drag * along / (Abs(along) + .5), -held * wall * side / Sqrt(side * side + .12 * along * along + .4));
    }
}
