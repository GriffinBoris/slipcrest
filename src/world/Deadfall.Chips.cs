using System.Runtime.InteropServices;
using Godot;
using Slipcrest.Rendering.Effects;
using Slipcrest.Simulation.Terrain;
using static System.MathF;

namespace Slipcrest.World;

// The wood that flies when a trunk bursts: long staves, splinters, and twigs out of the crown.
public partial class Deadfall
{
    /// <summary>A piece with two ends. Each of them flies and drags over the ground on its own, and
    /// together they keep its length, so it turns over and comes to lie as a stick does.</summary>
    private struct Chip
    {
        internal Vector3 A, B, PushA, PushB, Side;
        internal float Long, Wide, Deep, Spin, Drag, Age, Lasts, Form;
        internal int Batch;
        internal bool Lies;
        internal Color Tint;
    }

    private const int Staves = 220, Twigs = 90;
    // The staves and splinters, then the twigs of both kinds of tree.
    private readonly SprayBatch[] _wood = new SprayBatch[3];
    private readonly List<Chip> _chips = [];

    private float Range(float low, float high) => low + (high - low) * _rng.NextSingle();
    private Vector3 Around() => Vector3.Back.Rotated(Vector3.Up, Range(0, Mathf.Tau));

    // The foot of the trunk comes apart along its grain. Whoever hit it drives the pieces on, most
    // of all those at the height of the blow, so the long ones turn over.
    private void Burst(in Tree tree, in Rubble.Stone stone, bool foot, ReadOnlySpan<(Vector3 At, Vector3 Velocity)> riders)
    {
        var (at, pace) = (tree.Foot.Foot, stone.Velocity);
        float near = 25;
        foreach (var rider in riders)
            if (rider.At.DistanceSquaredTo(at) is var far && far < near) (near, pace) = (far, rider.Velocity);
        if (tree.Form == Bush) return;
        float thick = tree.Foot.Radius, high = foot ? tree.Foot.Length : 4 * thick;
        var ahead = (pace with { Y = 0 }).Normalized();
        Vector3 Kick(float y, Vector3 out_, float share) =>
            pace * (share * (.25f + .75f * Exp(-4 * (y - .6f) * (y - .6f)))) + out_ * (1.2f + .10f * pace.Length()) + Vector3.Up * Range(.5f, 3.2f);
        int staves = foot ? 15 : 0, splinters = foot ? 34 : 12;
        for (int i = 0; i < staves + splinters; i++)
        {
            bool stave = i < staves;
            var out_ = Around();
            float length = stave ? Range(.28f, .75f) * high : Range(.10f, .22f) + Range(0, .34f) * _rng.NextSingle();
            float low = Range(0, Max(.01f, high - length)), share = stave ? Range(.15f, .6f) : Range(.2f, .95f);
            // Nothing flies back through the one that hit it.
            if (out_.Dot(ahead) < -.2f) out_ = out_.Slide(ahead).Normalized();
            var side = ahead.Cross(Vector3.Up) * (i % 2 == 0 ? Range(.4f, 1.5f) : Range(-1.5f, -.4f));
            var a = at + tree.Foot.Up * low + out_ * (.6f * thick);
            var (push, twist) = (out_ + side, new Vector3(Range(-1, 1), Range(-1, 1), Range(-1, 1)) * (stave ? 1.2f : 3.5f));
            _chips.Add(new()
            {
                A = a, B = a + tree.Foot.Up * length, Long = length, Side = out_, PushA = Kick(low, push, share) + twist, PushB = Kick(low + length, push, share) - twist,
                Wide = stave ? Range(.28f, .72f) * thick : Range(.012f, .034f), Deep = stave ? Range(.35f, .7f) * thick : Range(.010f, .024f), Spin = Range(-6, 6),
                Drag = stave ? .15f : Range(.4f, 1.1f), Lasts = stave ? Range(45, 80) : Range(18, 40), Form = stave || _rng.Next(3) == 0 ? Loose + (tree.Form is >= 3 and < Palm ? 1 : 0) : Loose + 2, Tint = tree.Bark
            });
        }
        if (tree.Form < Palm)
            for (int i = 0; i < 12; i++) Shed(tree, at + tree.Foot.Up * (high + Range(.5f, 4.5f)) + Around() * Range(.3f, 1.6f), pace * .12f + Around() * Range(.2f, 1.4f));
    }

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
        _chips.Add(new()
        {
            A = at, B = at + way * length, Long = length, Side = Around(), PushA = push, PushB = push + Around() * .5f, Wide = length * 2, Deep = length * 2, Spin = Range(-2, 2), Drag = Range(3, 4.5f),
            Lasts = Range(20, 45), Form = Loose, Batch = tree.Form < 3 ? 1 : 2, Tint = tree.Tint * (1 - .3f * tree.Neighbours)
        });
    }

    // Move every piece by one frame and draw them.
    private void Fly(SandSimulation soil, float dt)
    {
        if (_chips.Count == 0 && Array.TrueForAll(_wood, batch => batch.Count == 0)) return;
        foreach (var batch in _wood) batch.Clear();
        int left = 0;
        var chips = CollectionsMarshal.AsSpan(_chips);
        // The last ones come first, so that the oldest go when there are too many.
        for (int i = chips.Length - 1; i >= 0; i--)
        {
            ref var chip = ref chips[i];
            chip.Age += dt;
            if (!chip.Lies && dt > 0) Move(soil, ref chip, Min(dt, .04f));
            var batch = _wood[chip.Batch];
            if (chip.Age > chip.Lasts || batch.Full)
            {
                chip.Lasts = 0;
                continue;
            }
            left++;
            var up = (chip.B - chip.A).Normalized();
            var side = chip.Side.Slide(up).Normalized();
            var basis = new Basis(side, up, side.Cross(up));
            // A twig lies along the other axis of its mesh.
            if (chip.Batch > 0) basis = new(side, side.Cross(up), up);
            // It sinks into the ground in the end.
            float sink = Mathf.SmoothStep(chip.Lasts - 2, chip.Lasts, chip.Age) * (chip.Wide + .05f);
            var row = batch.Add();
            SprayBatch.Place(row, basis.ScaledLocal(chip.Batch > 0 ? Vector3.One * (2 * chip.Long) : new(chip.Wide, chip.Long, chip.Deep)), (chip.A + chip.B) / 2 + Vector3.Down * sink);
            SprayBatch.Paint(row, chip.Tint, chip.Form, 0, chip.Batch > 0 ? 45 : Low, 0);
        }
        if (left < _chips.Count) _chips.RemoveAll(chip => chip.Lasts == 0);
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
        chip.PushA = (chip.PushA + Vector3.Down * (9.81f * dt)) * Exp(-chip.Drag * dt);
        chip.PushB = (chip.PushB + Vector3.Down * (9.81f * dt)) * Exp(-chip.Drag * dt);
        chip.A += chip.PushA * dt;
        chip.B += chip.PushB * dt;
        float over = chip.Batch > 0 ? .03f : .35f * Min(chip.Wide, chip.Deep);
        bool lies = true;
        for (int pass = 0; pass < 2; pass++)
        {
            var apart = chip.B - chip.A;
            var fix = apart * (.5f * (1 - chip.Long / Max(1e-3f, apart.Length())));
            lies &= Ground(soil, ref chip.A, a, fix, over) & Ground(soil, ref chip.B, b, -fix, over);
        }
        (chip.PushA, chip.PushB) = ((chip.A - a) / dt, (chip.B - b) / dt);
        var axis = (chip.B - chip.A).Normalized();
        chip.Side = chip.Side.Rotated(axis, chip.Spin * dt).Slide(axis).Normalized();
        if (!lies) return;
        chip.Spin *= Exp(-9 * dt);
        chip.Lies = chip.PushA.LengthSquared() + chip.PushB.LengthSquared() < .01f && chip.Age > .3f;

        // An end that is in the ground comes out of it, and friction holds it there.
        static bool Ground(SandSimulation soil, ref Vector3 end, Vector3 was, Vector3 fix, float over)
        {
            end += fix;
            float floor = (float)soil.Height(end.X, end.Z, was.Y + .3f) + over, deep = floor - end.Y;
            if (deep <= 0) return deep > -.02f;
            end.Y = floor;
            var slid = (end - was) with { Y = 0 };
            end -= slid.LimitLength(.7f * deep + .002f);
            return true;
        }
    }
}
