using Godot;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Rendering.Effects;

public partial class WheelSpray
{
    private static ArrayMesh? _patches, _fewPatches;

    // The patches of torn water of one strip, and then single drops, some of them in a row
    // like beads. splash.gdshader gives each its place and turns it to the eye. UV holds the
    // turn when little is thrown and the place in the row, UV2 a chance and 1 for a drop.
    private static ArrayMesh PatchMesh(bool lean)
    {
        ref var mesh = ref lean ? ref _fewPatches : ref _patches;
        if (mesh != null) return mesh;
        const int Row = 5;
        int patches = lean ? 4 : 12, drops = lean ? 10 : 50, count = patches + drops;
        var points = new Vector3[4 * count];
        var turns = new Vector2[4 * count];
        var chances = new Vector2[4 * count];
        var indices = new int[6 * count];
        for (int i = 0; i < count; i++)
        {
            int k0 = i - patches;
            bool drop = k0 >= 0;
            for (int k = 0; k < 4; k++)
            {
                points[4 * i + k] = new(k is 0 or 3 ? -1 : 1, k < 2 ? -1 : 1, 0);
                turns[4 * i + k] = drop ? new((k0 / Row + .5f) * Row / drops, (k0 % Row + .5f) / Row) : new((i + .5f) / patches, 0);
                chances[4 * i + k] = new(((drop ? patches + k0 / Row : i) + .5f) / 24, drop ? 1 : 0);
            }
            new[] { 0, 1, 2, 0, 2, 3 }.Select(k => 4 * i + k).ToArray().CopyTo(indices, 6 * i);
        }
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points;
        arrays[(int)Mesh.ArrayType.TexUV] = turns;
        arrays[(int)Mesh.ArrayType.TexUV2] = chances;
        arrays[(int)Mesh.ArrayType.Index] = indices;
        mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return mesh;
    }

    // Water that a tire or the frame pushes out of its way opens like a fan to each side. It
    // is a plume that points sideways: what leaves low shoots out flat over the water.
    private void Part(int i, double dt)
    {
        ref readonly var stir = ref _stirs[i];
        ref readonly var splash = ref _splash[i];
        float speed = (float)stir.Speed, girth = (float)stir.Girth;
        var on = new Vector3(stir.Motion.X, 0, stir.Motion.Z) / Mathf.Max(speed, .01f);
        var left = Vector3.Up.Cross(on);
        // It leaves where the tire cuts into the surface, a little ahead of the hub.
        var at = stir.At + on * Mathf.Min(.3f, .8f * (float)stir.Draft);
        // A puddle goes up muddy, but its fans carry no pieces of the ground.
        Color colour = default;
        float clear = .45f + .55f * (float)Smooth(.02, .3, stir.Depth);
        var soil = splash.Fan < Least ? default : Spoil.At(at, 1, out colour).In(clear, stir.Depth, ref colour) with { Water = 1 };
        for (int hand = -1; hand <= 1; hand += 2)
        {
            float lean = 1 + .8f * hand * splash.Lean;
            var kick = on * (.2f * speed) + left * (hand * splash.Out * lean * .95f) + Vector3.Up * (splash.Up * .92f * (.5f + .5f * lean));
            var aim = new Moment(at + left * (hand * .45f * girth), kick, 0, 4 + .9 * speed, clear * splash.Fan * lean * Mathf.Min(3.2f, 1.2f + .11f * speed),
                .45f * splash.Out, Heading(on), .1f, soil, colour, 1, Mathf.Pi / 2);
            if (Stream(4 + 2 * i + (hand + 1) / 2, aim, aim.At - on * (float)(speed * dt), dt) && _count[0] + _count[1] == 0) Point(new(-on.X, -on.Z), at, dt);
        }
    }

    // The ring of water that rises round a machine that falls in, and the column that shoots
    // up where it went in. Each entry is a piece of that ring, or of the column, at one moment.
    private const int Ring = 12;
    private readonly (Moment From, Moment To)[] _crown = new (Moment, Moment)[Ring * 26];
    private int _nextPiece;
    // Where the water is struck now, how the machine moves there and how much it pushes aside.
    private readonly record struct Dive(Vector3 At, Vector3 Motion, double Push, double Fall, double Depth, float Girth, float Heading);
    private Dive _dive;
    // The hole that a fall has left in the water, the surge that closes it, where they are
    // and how fast the machine fell. Then the share of the next ring that is due.
    private double _hole, _surge, _fell, _due;
    private Vector3 _entry;

    // What goes down pushes the water aside, more of it the faster and wider it is.
    private Dive Plunge(VehicleDynamics m)
    {
        double push = 0, wide = 0, fall = 0, depth = 0;
        Vector3 at = default, motion = default;
        foreach (var stir in _stirs)
        {
            // Under water it still pushes, but nothing flies.
            double down = -stir.Motion.Y, share = stir.Girth * Smooth(2, 7, down) * (1 - Smooth(.1, .9, stir.At.Y - m.Position.Y)) * Smooth(.04, .5, stir.Depth);
            if (stir.Draft <= 0 || share <= 0) continue;
            push += share;
            wide += stir.Girth;
            fall = Max(fall, down);
            depth += share * stir.Depth;
            at += stir.At * (float)share;
            motion += new Vector3(stir.Motion.X, 0, stir.Motion.Z) * (float)share;
        }
        return push < .004 ? default : new(at / (float)push, motion / (float)push, Min(3.6, 3.4 * wide) * push / wide, fall, depth / push, .55f * _body.W, Heading(m.Orientation.Z));
    }

    // The water rises as a crown, higher the faster the machine falls. Then it closes the
    // hole and throws up a column there, which the machine has left behind by then.
    private void Crown(double dt)
    {
        if (_dive.Push > 0)
        {
            _entry = _hole + _surge < .005 ? _dive.At : _entry.Lerp(_dive.At, (float)(1 - Exp(-dt * 12)));
            _fell = Max(_fell, _dive.Fall);
            _hole += _dive.Push * dt;
            _due = Min(_due + dt * 30, 2);
            for (; _due >= 1; _due--) Raise(_dive);
        }
        double closing = _hole * (1 - Exp(-6 * dt)), rising = _surge * (1 - Exp(-6 * dt));
        _hole -= closing;
        _surge += closing - rising;
        double column = 2.2 * rising / dt;
        if (column > .05)
        {
            var up = new Vector3(.45f * _rng.Randfn(), Level(new(0, (float)(2 + 1.15 * _fell) * Bulk, 0), 16).Y, .45f * _rng.Randfn());
            var foot = Lift(_entry, up, column, .9f, _dive with { Depth = 1 });
            Rise(foot with { Born = _clock - dt }, foot);
        }
        else if (_dive.Push <= 0) _hole = _surge = _fell = 0;
    }

    // A wide machine throws the water higher than a narrow one.
    private float Bulk => .5f + .36f * _body.W;

    private void Raise(in Dive dive)
    {
        Span<Moment> ring = stackalloc Moment[Ring];
        for (int i = 0; i < Ring; i++)
        {
            float turn = Mathf.Tau * i / Ring;
            var way = new Vector3(Mathf.Sin(turn), 0, Mathf.Cos(turn));
            // It never rises evenly, and what the machine drives ahead of it leans forward.
            float uneven = 1 + .22f * Mathf.Sin(3 * turn + _entry.X) + .16f * Mathf.Sin(5 * turn + _entry.Z) + .1f * _rng.Randfn();
            var up = Level(new(0, (1.3f + .95f * (float)dive.Fall) * uneven * Bulk, 0), 15);
            ring[i] = Lift(dive.At + way * dive.Girth, way * ((1 + .5f * (float)dive.Fall) * uneven) + dive.Motion.LimitLength(16) * .3f + up, dive.Push, 1.1f, dive);
        }
        for (int i = 0; i < Ring; i++) Rise(ring[i], ring[(i + 1) % Ring]);
    }

    private Moment Lift(Vector3 at, Vector3 kick, double amount, float spread, in Dive dive)
    {
        var water = Spoil.At(at, 1, out var colour).In(1, dive.Depth, ref colour) with { Water = 1 };
        return new(at, kick, _clock, 0, (float)Min(4, amount), spread, dive.Heading, .1f, water, colour, 1, Mathf.Pi / 2);
    }

    private void Rise(in Moment from, in Moment to)
    {
        _crown[_nextPiece] = (from, to);
        _nextPiece = (_nextPiece + 1) % _crown.Length;
    }
}
