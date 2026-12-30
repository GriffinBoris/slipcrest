using Godot;
using Slipcrest.Simulation.Terrain;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Rendering.Effects;

/// <summary>How the soil that a tire throws looks. The simulation decides when, where
/// and how hard. Where grounds blend these numbers blend, so no look has an edge.</summary>
internal readonly record struct Spoil
{
    /// <summary>The size of the plume in height and length, and with it how much is in the
    /// air. At 1 it flies as far as the simulation throws the soil. Turn this one first.</summary>
    internal float Size { get; init; }
    /// <summary>Metres across one loose grain or crumb.</summary>
    internal float Grain { get; init; }
    /// <summary>From fine sand that flows as one sheet to soil that leaves in pieces.</summary>
    internal float Clods { get; init; }
    /// <summary>How much of it hangs in the air as dust once it is dry.</summary>
    internal float Dust { get; init; }
    /// <summary>How far it draws out into strings once it is wet.</summary>
    internal float Sticky { get; init; }
    /// <summary>How much of the colour seen from afar is the soil and not what grows on it.</summary>
    internal float Bare { get; init; }

    // In the order of cover.bin.
    private static readonly Spoil[] Table =
    [
        new() { Size = 4.4f, Grain = .0012f, Clods = 0, Dust = .05f, Bare = 1 },
        new() { Size = 3, Grain = .0065f, Clods = .75f, Dust = 1, Sticky = .3f },
        new() { Size = 1.9f, Grain = .0075f, Clods = 1, Dust = .45f, Sticky = .45f },
        new() { Size = 1.5f, Grain = .006f, Clods = .55f, Dust = .7f, Sticky = 1, Bare = 1 },
        new() { Size = 1, Grain = .008f, Clods = .8f, Dust = .12f, Bare = 1 },
        new() { Size = 1.6f, Grain = .004f, Clods = .35f, Dust = .8f, Bare = 1 },
        new() { Size = 1, Grain = .005f, Clods = .4f, Dust = .5f, Sticky = .2f, Bare = 1 },
        new() { Size = 1.6f, Grain = .009f, Clods = .85f, Dust = .55f, Bare = .5f }
    ];

    private Spoil Plus(in Spoil s, float share) => new()
    {
        Size = Size + share * s.Size, Grain = Grain + share * s.Grain, Clods = Clods + share * s.Clods,
        Dust = Dust + share * s.Dust, Sticky = Sticky + share * s.Sticky, Bare = Bare + share * s.Bare
    };

    /// <summary>What leaves the ground at a point, and its colour in linear light.</summary>
    internal static Spoil At(Vector3 p, double moisture, out Color colour)
    {
        Spoil s = default;
        for (int k = 0; k < Table.Length; k++)
            if (Island.Share(p.X, p.Z, (Soil)k) is > .002 and var share) s = s.Plus(Table[k], (float)share);
        var soil = Island.Ground(p.X, p.Z).Colour;
        colour = new Color(soil.X, soil.Y, soil.Z).Lerp(Island.Tint(p.X, p.Z).SrgbToLinear(), s.Bare);
        // Damp sand comes away in lumps, and no wet ground gives up dust.
        float damp = (float)Smooth(.08, .26, moisture), wet = (float)Smooth(.45, .85, moisture);
        return s with
        {
            Clods = Mathf.Lerp(s.Clods, Mathf.Max(s.Clods, .55f), damp), Dust = s.Dust * (1 - damp),
            Grain = s.Grain * (1 + .8f * damp), Sticky = s.Sticky * wet
        };
    }
}
