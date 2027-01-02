using Godot;
using static System.MathF;

namespace Slipcrest.World;

/// <summary>Trees as bodies. Each has a whole one that stands and, right after it, what comes
/// down once the foot of its trunk has burst.</summary>
internal static class Timber
{
    /// <summary>A trunk from its foot to its tip: how long it is, its radius at the foot and how
    /// much thinner it gets with each metre.</summary>
    internal readonly record struct Trunk(Vector3 Foot, Vector3 Up, float Length, float Radius, float Taper)
    {
        internal float At(float height) => Max(Twig, Radius - Taper * height);
    }

    /// <summary>What a trunk is made of. Bears is the work in joules that breaks it at one metre of
    /// thickness, and grows with the third power of that. Weight is that of a cubic metre
    /// and Crown what the branches weigh as a share of the trunk. Burst is how far up it bursts
    /// when it is hit faster than Gives. Slower, it gives way at its roots.</summary>
    internal sealed record Wood(float Bears, float Weight, float Crown, float Burst, float Gives)
    {
        /// <summary>The work in joules that breaks a trunk so thick.</summary>
        internal double Work(double thick) => Bears * thick * thick * thick;
    }

    // Just over the head of whoever rides through it.
    private const float Head = 2.2f;
    internal static readonly Wood Pine = new(33700, 450, .25f, Head, 2), Alder = new(33700, 500, .35f, Head, 2),
        Palm = new(24000, 320, .3f, Head, 2), Thorn = new(33700, 650, .5f, Head, 2), Dead = new(22000, 420, 0, Head, 2), Bush = new(45, 8, .5f, 0, 0);

    // How thin a stem is that stops nobody.
    internal const float Twig = .02f;
    // How much of a trunk sticks out of the ground where it came down. The thicker ones press
    // themselves in, so that everybody can ride over them.
    internal const float Lying = .2f;
    // How deep the roots go that hold a tree while it goes over, and how high its stump is.
    private const float Roots = .25f;
    internal const float Stump = .1f;
    // Above this share of a trunk there are only twigs and leaves, unless most of its weight is there.
    private const float Stiff = .7f;

    // Rules that Strewn does not have.
    private const int Site = 30, Woods = 31;
    /// <summary>The name of a tree of the woods after its square.</summary>
    internal static uint Name(Vector2I square) => Strewn.Piece.Name(Woods, square.X, square.Y);
    /// <summary>The name of something that grows at a site.</summary>
    internal static uint Name(int site, int number) => Strewn.Piece.Name(Site, number, site - 1024);
    internal static bool Wild(uint key) => Strewn.Piece.Number(key) == Woods;
    /// <summary>Whether it grew there. The dead trunks of a swamp are laid out with the driftwood.</summary>
    internal static bool Grew(uint key) => Strewn.Piece.Number(key) >= Site;

    /// <summary>Plant a tree: its stump, the whole of it, and what would be left above the place where it bursts.</summary>
    internal static void Plant(LandmarkSolids solids, uint key, int piece, in Trunk trunk, Wood wood)
    {
        float cut = Cut(trunk, wood), root = .7f * trunk.Radius;
        solids.Add(new LandmarkSolids.Block(trunk.Foot + Vector3.Up * (Stump - .05f), Basis.Identity, new(root, .01f, root), .05f));
        // What is left reaches as far past the middle of its weight as it begins before it. It would
        // stand on its head otherwise.
        float stiff = Min(trunk.Length, Max(Stiff * trunk.Length, 2 * Weigh(trunk, wood, cut).Middle - cut)), middle = (cut + stiff) / 2;
        var (low, high) = (Rod(trunk, cut, middle), Rod(trunk, middle, stiff));
        // As thick as at its foot wherever a machine can hit it.
        Lay(solids, key, piece, trunk, wood, -Roots, [high, low, Rod(trunk with { Taper = 0 }, -Roots, cut)]);
        Lay(solids, key | 1, piece, trunk, wood, cut, [high, low]);
    }

    /// <summary>Plant what grows at a site, in the shape that DesertPlants gives it.</summary>
    internal static void Plant(LandmarkSolids solids, uint key, int piece, string kind, in Transform3D pose)
    {
        float size = pose.Basis.Column0.Length();
        if (kind == "palm") Plant(solids, key, piece, new(pose.Origin, Vector3.Up, 7.6f * size, .235f * size, .022f), Palm);
        else if (kind == "tree") Plant(solids, key, piece, new(pose.Origin, Vector3.Up, 4 * size, .27f * size, .04f), Thorn);
        else
        {
            // A bush is as wide as it is high while it stands. Once it lies, its stems are in nobody's way.
            var bush = new Trunk(pose.Origin, Vector3.Up, .9f * size, .36f * size, 0);
            Lay(solids, key, piece, bush, Bush, 0, [Rod(bush, 0, bush.Length)]);
            Lay(solids, key | 1, piece, bush, Bush, 0, [Rod(bush with { Radius = Twig }, 0, bush.Length)]);
        }
    }

    /// <summary>A trunk after the two rods that stand for it in a model.</summary>
    internal static Trunk Measure(LandmarkModel.Solid[] rods, in Transform3D pose)
    {
        var (low, high) = (LandmarkSolids.Lay(rods[0], pose), LandmarkSolids.Lay(rods[1], pose));
        var half = high.Turn * high.Half;
        var way = high.At + half * Sign(half.Y) - pose.Origin;
        float length = way.Length() / .8f;
        return new(pose.Origin, way.Normalized(), length, low.Radius, 2.5f * (low.Radius - high.Radius) / length);
    }

    /// <summary>How far up a trunk bursts.</summary>
    internal static float Cut(in Trunk trunk, Wood wood) => Min(wood.Burst, .6f * trunk.Length);

    /// <summary>A trunk after the solids of its tree, up to where it bursts.</summary>
    internal static Trunk Read(LandmarkSolids solids, int tree)
    {
        ref readonly var body = ref solids.Bodies[tree];
        var (low, foot) = (solids.Blocks[body.First + body.Count - 2], solids.Blocks[body.First + body.Count - 1]);
        var up = foot.Turn.Y;
        float cut = 2 * (foot.Half.Y + foot.Radius) - Roots, middle = cut + low.Half.Y + low.Radius;
        return new(foot.At + up * (Roots - foot.Half.Y - foot.Radius), up, cut, foot.Radius, (foot.Radius - low.Radius) / middle);
    }

    /// <summary>How high up a tree broke that no longer stands.</summary>
    internal static float Break(LandmarkSolids solids, int body) => solids.Left(body) ? Read(solids, body - 1).Length : Stump;

    // A rod between two heights, as thick as the trunk is in its middle.
    private static LandmarkSolids.Block Rod(in Trunk trunk, float low, float high)
    {
        float thick = trunk.At((low + high) / 2);
        return new(trunk.Foot + trunk.Up * ((low + high) / 2), Upright(trunk), new(0, Max(.01f, (high - low) / 2 - thick), 0), thick);
    }

    private static Basis Upright(in Trunk trunk) => new(new Quaternion(Vector3.Up, trunk.Up));

    private static void Lay(LandmarkSolids solids, uint key, int piece, in Trunk trunk, Wood wood, float from, LandmarkSolids.Block[] rods)
    {
        var (mass, middle, build) = Weigh(trunk, wood, from);
        solids.Add(key, piece, new(Upright(trunk), trunk.Foot + trunk.Up * middle), mass, build, rods, wood);
    }

    // What a tree weighs from a height on, how far up the middle of that is, and how it resists a turn.
    private static (float Mass, float Middle, Vector3 Build) Weigh(in Trunk trunk, Wood wood, float from)
    {
        // Slices of the trunk, and of its crown, which begins a third of the way up.
        const int slices = 12;
        float mass = 0, middle = 0, across = 0, along = 0, whole = 0, step = trunk.Length / slices;
        for (int i = 0; i < slices; i++) whole += Log(trunk, (i + .5f) * step, step, wood);
        for (int i = 0; i < slices; i++)
        {
            float y = (i + .5f) * step, r = trunk.At(y), reach = .15f * (trunk.Length - y) + .3f;
            if (y < from) continue;
            float log = Log(trunk, y, step, wood), twigs = y > trunk.Length / 3 ? 1.5f * wood.Crown * whole / slices : 0, m = log + twigs;
            mass += m;
            middle += m * y;
            across += m * y * y;
            along += .5f * (log * r * r + twigs * reach * reach);
        }
        middle /= mass;
        across = across - mass * middle * middle + along / 2;
        return (mass, middle, new(across, along, across));
    }

    private static float Log(in Trunk trunk, float y, float long_, Wood wood) => Mathf.Pi * trunk.At(y) * trunk.At(y) * long_ * wood.Weight;
}
