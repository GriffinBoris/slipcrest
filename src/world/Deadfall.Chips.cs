using System.Runtime.InteropServices;
using Godot;
using Slipcrest.Rendering.Effects;
using Slipcrest.Simulation.Terrain;
using static System.MathF;

namespace Slipcrest.World;

// The wood that flies when a trunk bursts: thirds of it, splinters, chips, and twigs out of the crown.
public partial class Deadfall
{
    /// <summary>A piece with two ends. Each of them flies and drags over the ground on its own, and
    /// together they keep its length, so it turns over and comes to lie as a stick does.</summary>
    private struct Chip
    {
        internal Vector3 A, B, PushA, PushB, Side;
        // Clear is how far it can go before it may meet the ground, and Ends when it is gone.
        internal float Long, Wide, Deep, Spin, Drag, Clear, Ends, Form;
        internal int Batch;
        internal bool Lies;
        internal Basis Pose;
        internal Color Tint;
    }

    // Wedges, splinters, and the twigs of both kinds of tree, and how many of each there may be.
    internal const int Shapes = 4;
    private static readonly int[] Most = [90, 420, 90, 90];
    private readonly SprayBatch[] _wood = new SprayBatch[Shapes];
    private readonly List<Chip> _chips = [];
    // The time, and when one of them next has something to do. They sink into the ground in their last seconds.
    private float _clock, _wake;
    private const float Sinks = 2;

    private float Range(float low, float high) => low + (high - low) * _rng.NextSingle();
    private Vector3 Around() => Vector3.Back.Rotated(Vector3.Up, Range(0, Mathf.Tau));

    // The foot of the trunk comes apart along its grain. Whoever hit it drives the pieces on ahead
    // or out of the way to the sides, and each of them turns as it likes. All of them are gone
    // before the tree may stand there again.
    private void Burst(in Tree tree, in Rubble.Stone stone, bool foot, ReadOnlySpan<(Vector3 At, Vector3 Velocity)> riders)
    {
        if (tree.Form == Bush) return;
        var (at, up, pace) = (tree.Foot.Foot, tree.Foot.Up, stone.Velocity);
        float near = 25;
        foreach (var rider in riders)
            if (rider.At.DistanceSquaredTo(at) is var far && far < near) (near, pace) = (far, rider.Velocity);
        float thick = tree.Foot.Radius, high = foot ? tree.Foot.Length : 4 * thick;
        var ahead = new Vector3(pace.X, 0, pace.Z);
        int bark = Coat(tree);
        Color tint = tree.Bark;
        // They begin as the trunk that they were. A palm has no long grain, and comes apart in chunks.
        bool palm = tree.Form == Palm;
        for (int i = foot ? palm ? 9 : 3 : 0; i > 0; i--)
        {
            float length = palm ? Range(.25f, .55f) : Range(.3f, .68f) * high, wide = thick * (palm ? Range(.45f, .7f) : 1);
            Throw(0, Range(.5f * length, high - .5f * length), length, wide, wide, Mathf.Tau / 3 * (i % 3) + Range(-.3f, .3f), .6f * thick, Range(0, .25f), Range(3, 9), .1f, Range(40, 56), bark);
        }
        for (int i = foot ? palm ? 14 : 9 : 3; i > 0; i--)
            Throw(1, Range(.1f, .9f) * high, Range(.28f, .62f) * (palm ? .6f : 1), Min(thick, Range(.045f, .095f)), Min(thick, Range(.03f, .07f)), Range(-PI, PI), .5f * thick, Range(.2f, .8f), Range(5, 14), Range(.2f, .5f), Range(18, 40), i % 3 == 0 ? Bare(bark) : bark);
        for (int i = foot ? 36 : 12; i > 0; i--)
        {
            float length = .04f + .20f * Range(0, 1) * Range(0, 1);
            Throw(1, Range(.05f, .95f) * high, length, length * Range(.3f, .6f), length * Range(.15f, .35f), Range(-PI, PI), .8f * thick, Range(0, PI), Range(8, 25), Range(.5f, 1.4f), Range(8, 20), i % 2 == 0 ? Bare(bark) : bark);
        }
        if (tree.Form < Palm)
            for (int i = 0; i < 12; i++) Shed(tree, at + up * (high + Range(.5f, 4.5f)) + Around() * Range(.3f, 1.6f), pace * .12f + Around() * Range(.2f, 1.4f));

        // Its place in the trunk is a height, a turn from the way of the blow and a distance from the heart.
        void Throw(int batch, float y, float length, float wide, float deep, float turn, float off, float tilt, float spin, float drag, float lasts, float form)
        {
            var side = (ahead + Vector3.Right * .01f).Normalized().Rotated(Vector3.Up, turn).Slide(up).Normalized();
            var axis = up.Rotated(Around(), tilt);
            // From those that fly straight on, and faster than what hit them, to those that only go aside.
            float way = Mathf.AngleDifference(0, turn) * .42f;
            var push = (ahead * (1.25f * Cos(way)) + ahead.Rotated(Vector3.Up, PI / 2) * (.65f * Sin(way))) * (Range(.8f, 1.1f) * (.8f + .2f * Exp(-2 * (y - .7f) * (y - .7f))))
                + side * Range(.2f, 1.4f) + Vector3.Up * Range(.6f, 3.4f);
            var (middle, half, twist) = (at + up * y + side * off, axis * (length / 2), axis.Cross(Around()).Normalized() * (spin * length / 2));
            Add(new()
            {
                A = middle - half, B = middle + half, PushA = push - twist, PushB = push + twist, Side = side, Long = length, Wide = wide, Deep = deep,
                Spin = Range(-8, 8), Drag = drag, Ends = _clock + lasts, Form = form, Batch = batch, Tint = tint
            });
        }
    }

    // What its wood is covered with.
    private static int Coat(in Tree tree) => tree.Form switch { Palm => Husk, >= 3 and < Palm => Loose + 1, _ => Loose };
    private static int Bare(int bark) => bark == Husk ? Husk : Loose + 2;
    private static bool Twig(in Chip chip) => chip.Batch > 1;

    // Its crown has come down, and shakes off what breaks there.
    private void Land(SandSimulation soil, ref Tree tree, in Rubble.Stone stone)
    {
        tree.Landed = true;
        if (tree.Form >= Palm) return;
        float length = tree.Frame.Basis.Y.Length() * (tree.Form < 3 ? 15 : 10);
        for (int i = 0; i < 18; i++)
        {
            var at = stone.At + stone.Turn.Y * (length * Range(-.15f, .5f)) + Around() * Range(0, 1.8f);
            at.Y = (float)soil.Height(at.X, at.Z, at.Y + 1) + Range(.2f, 1.2f);
            Shed(tree, at, Around() * Range(.3f, 1.8f) + Vector3.Up * Range(.5f, 2.6f));
        }
    }

    private void Shed(in Tree tree, Vector3 at, Vector3 push)
    {
        float length = Range(.22f, .6f);
        var way = (Around() + Vector3.Up * Range(-.5f, .5f)).Normalized();
        Add(new()
        {
            A = at, B = at + way * length, Long = length, Side = Around(), PushA = push, PushB = push + Around() * .5f, Wide = length * 2, Deep = length * 2, Spin = Range(-2, 2), Drag = Range(3, 4.5f),
            Ends = _clock + Range(20, 45), Form = Loose, Batch = tree.Form < 3 ? 2 : 3, Tint = tree.Tint * (1 - .3f * tree.Neighbours)
        });
    }

    private void Add(in Chip chip)
    {
        _chips.Add(chip);
        _wake = 0;
    }

    // Move every piece by one frame and draw them.
    private void Fly(SandSimulation soil, float dt)
    {
        _clock += dt;
        if (dt <= 0 || _clock < _wake) return;
        foreach (var batch in _wood) batch.Clear();
        _wake = float.MaxValue;
        var chips = CollectionsMarshal.AsSpan(_chips);
        // The last ones come first, so that the oldest go when there are too many.
        for (int i = chips.Length - 1; i >= 0; i--)
        {
            ref var chip = ref chips[i];
            var batch = _wood[chip.Batch];
            if (_clock > chip.Ends || batch.Full)
            {
                chip.Ends = 0;
                continue;
            }
            if (!chip.Lies) Move(soil, ref chip, Min(dt, .04f));
            _wake = Min(_wake, chip.Lies ? chip.Ends - Sinks : 0);
            float sunk = Mathf.SmoothStep(chip.Ends - Sinks, chip.Ends, _clock) * (chip.Wide + .05f);
            var row = batch.Add();
            SprayBatch.Place(row, chip.Pose, (chip.A + chip.B) / 2 + Vector3.Down * sunk);
            SprayBatch.Paint(row, chip.Tint, chip.Form, 0, Twig(chip) ? 45 : Low, 0);
        }
        _chips.RemoveAll(chip => chip.Ends == 0);
        foreach (var batch in _wood) batch.Draw();
    }

    /// <summary>Keep the wood that flies for a replay, or show what was kept.</summary>
    internal void Save(SprayBatch.Rows[] rows)
    {
        for (int i = 0; i < _wood.Length; i++) _wood[i].Save(rows[i]);
    }

    internal void Show(SprayBatch.Rows[] rows)
    {
        for (int i = 0; i < _wood.Length; i++) _wood[i].Show(rows[i]);
    }

    private static void Move(SandSimulation soil, ref Chip chip, float dt)
    {
        var (a, b) = (chip.A, chip.B);
        float slower = 1 / (1 + chip.Drag * dt);
        chip.A += (chip.PushA + Vector3.Down * (9.81f * dt)) * (slower * dt);
        chip.B += (chip.PushB + Vector3.Down * (9.81f * dt)) * (slower * dt);
        // High up there is no ground to look for.
        chip.Clear -= 2 * Max(chip.A.DistanceTo(a), chip.B.DistanceTo(b));
        bool air = chip.Clear > 0, lies = false;
        float over = Twig(chip) ? .03f : .35f * Min(chip.Wide, chip.Deep), floorA = 0, floorB = 0;
        if (!air) (floorA, floorB) = ((float)soil.Height(chip.A.X, chip.A.Z, a.Y + .3f) + over, (float)soil.Height(chip.B.X, chip.B.Z, b.Y + .3f) + over);
        for (int pass = 0; pass < (air ? 1 : 2); pass++)
        {
            var apart = chip.B - chip.A;
            var fix = apart * (.5f * (1 - chip.Long / Max(1e-3f, apart.Length())));
            (chip.A, chip.B) = (chip.A + fix, chip.B - fix);
            if (air) break;
            float one = Free(ref chip.A, a, floorA), other = Free(ref chip.B, b, floorB);
            (chip.Clear, lies) = (Min(one, other), Max(one, other) < .02f);
        }
        (chip.PushA, chip.PushB) = ((chip.A - a) / dt, (chip.B - b) / dt);
        var axis = (chip.B - chip.A).Normalized();
        var side = chip.Side = (chip.Side + axis.Cross(chip.Side) * (chip.Spin * dt)).Slide(axis).Normalized();
        // A twig lies along the other axis of its mesh.
        chip.Pose = Twig(chip) ? new(side * (2 * chip.Long), side.Cross(axis) * (2 * chip.Long), axis * (2 * chip.Long)) : new(side * chip.Wide, axis * chip.Long, side.Cross(axis) * chip.Deep);
        if (!lies) return;
        chip.Spin /= 1 + 9 * dt;
        chip.Lies = chip.PushA.LengthSquared() + chip.PushB.LengthSquared() < .01f;

        // How high an end is. One that is in the ground comes out of it, and friction holds it there.
        static float Free(ref Vector3 end, Vector3 was, float floor)
        {
            float high = end.Y - floor;
            if (high >= 0) return high;
            end.Y = floor;
            end -= ((end - was) with { Y = 0 }).LimitLength(.002f - .7f * high);
            return 0;
        }
    }
}
