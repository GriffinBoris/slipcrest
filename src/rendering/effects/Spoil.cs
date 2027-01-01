using Godot;
using Slipcrest.Simulation.Terrain;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Rendering.Effects;

/// <summary>How the soil that a tire throws looks. The simulation decides when, where
/// and how hard. Where grounds blend these numbers blend, so no look has an edge.</summary>
internal readonly record struct Spoil
{
    /// <summary>The share of the speed of the tread that it takes on, and so how high and far it
    /// flies. Turn this one for the size of a plume.</summary>
    internal float Lift { get; init; }
    /// <summary>How much of the view a litre of it hides. Turn this one for how full a plume is.</summary>
    internal float Thick { get; init; }
    /// <summary>Metres across one loose grain or crumb.</summary>
    internal float Grain { get; init; }
    /// <summary>From fine sand that flows as one sheet to soil that leaves in pieces.</summary>
    internal float Clods { get; init; }
    /// <summary>How much of it hangs in the air as dust once it is dry.</summary>
    internal float Dust { get; init; }
    /// <summary>How far it draws out into strings once it is wet.</summary>
    internal float Sticky { get; init; }
    /// <summary>The share of water, from soil at 0 to nothing but water at 1.</summary>
    internal float Water { get; init; }
    /// <summary>How much air is beaten into the water: from a clear sheet at 0 to a white jet
    /// of drops at 1.</summary>
    internal float Air { get; init; }
    /// <summary>How much of the colour seen from afar is the soil and not what grows on it.</summary>
    internal float Bare { get; init; }
    /// <summary>From round lumps to thin plates.</summary>
    internal float Flat { get; init; }
    /// <summary>From soil that crumbles to stones, each with a tone of its own.</summary>
    internal float Hard { get; init; }
    /// <summary>How brown it stirs up shallow water.</summary>
    internal float Silt { get; init; }
    /// <summary>How bright a fresh break is against the ground that the weather has bleached.</summary>
    internal float Core { get; init; }

    // In the order of cover.bin.
    private static readonly Spoil[] Table =
    [
        new() { Lift = .9f, Thick = 1.3f, Grain = .0012f, Dust = .10f, Bare = 1, Silt = .12f, Core = 1 },
        new() { Lift = .66f, Thick = 4, Grain = .0065f, Clods = .75f, Dust = 1, Sticky = .3f, Silt = .6f, Core = .75f },
        new() { Lift = .66f, Thick = 2.8f, Grain = .0075f, Clods = 1, Dust = .45f, Sticky = .45f, Silt = .8f, Core = .66f },
        new() { Lift = .70f, Thick = .8f, Grain = .0085f, Clods = .85f, Dust = .7f, Sticky = 1, Bare = .45f, Silt = 1, Core = .82f },
        new() { Lift = .62f, Thick = 3.2f, Grain = .0085f, Clods = .9f, Dust = .6f, Bare = .7f, Flat = .3f, Hard = .8f, Silt = .3f, Core = .85f },
        new() { Lift = .62f, Thick = 3.8f, Grain = .0051f, Clods = .35f, Dust = .9f, Bare = 1, Flat = .5f, Hard = .4f, Silt = .4f, Core = .9f },
        new() { Lift = .64f, Thick = 3.4f, Grain = .006f, Clods = .5f, Dust = .8f, Sticky = .1f, Bare = .6f, Flat = 1, Hard = .3f, Silt = .3f, Core = 1.12f },
        new() { Lift = .62f, Thick = 2.8f, Grain = .009f, Clods = .85f, Dust = .75f, Bare = .9f, Hard = 1, Silt = .2f, Core = .95f }
    ];

    private Spoil Plus(in Spoil s, float share) => new()
    {
        Lift = Lift + share * s.Lift, Thick = Thick + share * s.Thick, Grain = Grain + share * s.Grain, Clods = Clods + share * s.Clods,
        Dust = Dust + share * s.Dust, Sticky = Sticky + share * s.Sticky, Bare = Bare + share * s.Bare,
        Water = Water + share * s.Water, Flat = Flat + share * s.Flat, Hard = Hard + share * s.Hard, Silt = Silt + share * s.Silt, Core = Core + share * s.Core
    };

    /// <summary>On the way from this soil to another one.</summary>
    internal Spoil Toward(in Spoil next, float share) => default(Spoil).Plus(this, 1 - share).Plus(next, share) with { Air = next.Air };

    private static readonly Spoil Clear = new() { Lift = .55f, Thick = 3.2f, Grain = .0065f, Sticky = 1, Water = 1, Core = 1 };
    private static readonly Color Pale = new(.80f, .87f, .90f);

    /// <summary>The same soil stirred into this much water. A puddle goes up as brown as
    /// its bed is muddy, and the deeper it is the less of the bed gets into it.</summary>
    internal Spoil In(float water, double depth, ref Color colour)
    {
        colour = colour.Lerp(Pale, water * (1 - (float)Smooth(0, .8, Silt * (1 - Smooth(.1, .4, depth)))));
        return default(Spoil).Plus(this, 1 - water).Plus(Clear, water);
    }

    /// <summary>What leaves the ground at a point, and its colour in linear light.</summary>
    internal static Spoil At(Vector3 p, double moisture, out Color colour)
    {
        Spoil s = default;
        for (int k = 0; k < Table.Length; k++)
            if (Island.Share(p.X, p.Z, (Soil)k) is > .002 and var share) s = s.Plus(Table[k], (float)share);
        var soil = Island.Ground(p.X, p.Z).Colour;
        colour = new Color(soil.X, soil.Y, soil.Z).Lerp(Island.Tint(p.X, p.Z).SrgbToLinear(), s.Bare);
        // Damp sand holds together, so it comes away low and in lumps. No wet ground gives up dust.
        float damp = (float)Smooth(.08, .26, moisture), wet = (float)Smooth(.45, .85, moisture);
        float lumps = damp * Mathf.Max(0, .55f - s.Clods);
        return s with
        {
            // Lumps fill more of the view than the grains that they are made of.
            Lift = Mathf.Lerp(s.Lift, Mathf.Min(s.Lift, .74f), damp), Thick = s.Thick * (1 + 2 * lumps), Clods = s.Clods + lumps, Dust = s.Dust * (1 - damp),
            Grain = Mathf.Lerp(s.Grain, Mathf.Max(1.8f * s.Grain, .0056f), damp), Sticky = s.Sticky * wet
        };
    }
}
