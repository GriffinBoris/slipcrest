using Godot;

namespace Slipcrest.Simulation.Terrain;

/// <summary>What the ground is made of, in the order of cover.bin.</summary>
public enum Soil { Sand, Turf, Litter, Mud, Lava, Sandstone, Salt, Gravel }

/// <summary>Everything the ride needs to know about a kind of ground. The ground
/// at a point is the mixture of these rows by the shares in the survey, so a
/// boundary has no line on which a tire changes its mind.</summary>
public readonly record struct Mixture
{
    /// <summary>Dry friction against firm sand, and the part of it lost when wet.</summary>
    public double Grip { get; init; }
    public double Slip { get; init; }
    /// <summary>How freely the grains move, and how much of that the drifts decide.</summary>
    public double Loose { get; init; }
    public double Drifts { get; init; }
    /// <summary>Metres of loose cap over the firm bed, and the damp held below it.</summary>
    public double Cap { get; init; }
    public double Damp { get; init; }
    /// <summary>What water makes of it: clay that clogs a tread, or a firm beach.</summary>
    public double Clay { get; init; }
    public double Packs { get; init; }
    /// <summary>How wet rain makes it at most, and the seconds it stays so. Rain must not take
    /// more than a seventh of the grip of rock and turf, so it wets them less than a stream does.</summary>
    public double Holds { get; init; }
    public double Dries { get; init; }
    /// <summary>How much of it stands in the hollows instead of draining.</summary>
    public double Pools { get; init; }
    /// <summary>Relief finer than the survey: long swells, hummocks with roots, and
    /// the stones, plates and blocks of the scans. All as shares of their full height.</summary>
    public double Swell { get; init; }
    public double Hummock { get; init; }
    public double Stones { get; init; }
    public double Plates { get; init; }
    public double Blocks { get; init; }
    /// <summary>How far beds stand out of a wall as ledges.</summary>
    public double Beds { get; init; }
    /// <summary>Dust a dry tire raises, and its colour in linear light.</summary>
    public double Dust { get; init; }
    public Vector3 Colour { get; init; }

    // The shader repeats the relief columns in shaders/island.gdshaderinc.
    private static readonly Mixture[] Table =
    [
        new() { Grip = 1, Loose = .5, Drifts = 1, Cap = .054, Damp = 1, Packs = 1, Swell = 1, Dust = 1, Holds = .55, Dries = 300, Colour = new(.58f, .41f, .25f) },
        new() { Grip = 1.02, Slip = .24, Loose = .16, Cap = .05, Damp = .7, Clay = .3, Swell = .35, Hummock = .42, Dust = .22, Holds = .6, Dries = 360, Pools = .35, Colour = new(.30f, .22f, .13f) },
        new() { Grip = .95, Slip = .22, Loose = .40, Cap = .11, Damp = .8, Clay = .6, Hummock = 1, Dust = .12, Holds = .66, Dries = 400, Pools = .35, Colour = new(.17f, .12f, .07f) },
        new() { Grip = .9, Loose = .62, Cap = .12, Damp = 1, Clay = 1, Hummock = .3, Dust = .1, Holds = .84, Dries = 420, Pools = 1, Colour = new(.20f, .16f, .12f) },
        new() { Grip = 1.06, Slip = .32, Loose = .06, Cap = .03, Damp = .1, Blocks = 1, Beds = 1, Dust = .16, Holds = .58, Dries = 140, Pools = .4, Colour = new(.11f, .10f, .095f) },
        new() { Grip = 1.12, Slip = .30, Loose = .05, Cap = .03, Damp = .1, Plates = .3, Beds = 1, Dust = .3, Holds = .6, Dries = 180, Pools = .8, Colour = new(.55f, .27f, .15f) },
        new() { Grip = 1.03, Slip = .3, Loose = .08, Cap = .04, Damp = .3, Clay = .3, Plates = 1, Dust = .7, Holds = .6, Dries = 260, Pools = 1.5, Colour = new(.76f, .70f, .62f) },
        new() { Grip = .96, Slip = .1, Loose = .24, Drifts = .15, Cap = .05, Damp = .3, Clay = .05, Stones = 1, Dust = .5, Holds = .7, Dries = 170, Pools = .4, Colour = new(.36f, .30f, .23f) }
    ];

    internal static ref readonly Mixture Of(Soil soil) => ref Table[(int)soil];

    internal Mixture Plus(in Mixture m, double share) => new()
    {
        Grip = Grip + share * m.Grip, Slip = Slip + share * m.Slip,
        Loose = Loose + share * m.Loose, Drifts = Drifts + share * m.Drifts,
        Cap = Cap + share * m.Cap, Damp = Damp + share * m.Damp,
        Clay = Clay + share * m.Clay, Packs = Packs + share * m.Packs,
        Swell = Swell + share * m.Swell, Hummock = Hummock + share * m.Hummock,
        Stones = Stones + share * m.Stones, Plates = Plates + share * m.Plates, Blocks = Blocks + share * m.Blocks,
        Beds = Beds + share * m.Beds,
        Holds = Holds + share * m.Holds, Dries = Dries + share * m.Dries, Pools = Pools + share * m.Pools,
        Dust = Dust + share * m.Dust, Colour = Colour + (float)share * m.Colour
    };
}
