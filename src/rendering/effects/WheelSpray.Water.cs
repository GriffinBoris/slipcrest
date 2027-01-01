using Godot;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Rendering.Effects;

public partial class WheelSpray
{
    private static readonly ArrayMesh?[] _splashes = new ArrayMesh?[4];

    // The water of one strip: patches of mist, up to two films, clusters of drops and then
    // single drops. splash.gdshader says what the numbers mean. A fall lifts whole water,
    // which has no clusters.
    private static ArrayMesh SplashMesh(bool fall, bool lean)
    {
        ref var mesh = ref _splashes[(fall ? 2 : 0) + (lean ? 1 : 0)];
        if (mesh != null) return mesh;
        var (patches, clusters, drops, rows) = (fall, lean) switch
        {
            (true, false) => (6, 0, 30, 6), (true, true) => (3, 0, 10, 4), (false, false) => (2, 14, 10, 4), _ => (1, 7, 5, 3)
        };
        var points = new List<Vector3>();
        var turns = new List<Vector2>();
        var kinds = new List<Vector2>();
        var indices = new List<int>();
        for (int i = 0; i < patches; i++) Round(new((i + .5f) / patches, 0), new((i + .5f) / 24, 0));
        // Water that is pushed aside is one film. A tail is as wide as its tire and needs two.
        foreach (float side in fall || lean ? [0f] : new[] { -.4f, .4f })
            for (int n = 0; n <= rows; n++)
                for (int k = 0; k < 2; k++)
                {
                    if (n < rows && k == 0) indices.AddRange(new[] { 0, 1, 3, 0, 3, 2 }.Select(c => points.Count + c));
                    points.Add(new(k, n / (float)rows, side));
                    turns.Add(default);
                    kinds.Add(new(0, 2));
                }
        for (int i = 0; i < clusters; i++) Round(new((i + .5f) / clusters, 0), new((i + 24.5f) / 24, 3));
        for (int i = 0; i < drops; i++) Round(new((i + .5f) / drops, 0), new((i + 48.5f) / 24, 1));
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points.ToArray();
        arrays[(int)Mesh.ArrayType.TexUV] = turns.ToArray();
        arrays[(int)Mesh.ArrayType.TexUV2] = kinds.ToArray();
        arrays[(int)Mesh.ArrayType.Index] = indices.ToArray();
        mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return mesh;

        // The smallest triangle around a circle.
        void Round(Vector2 turn, Vector2 kind)
        {
            for (int k = 0; k < 3; k++)
            {
                indices.Add(points.Count);
                points.Add(new(2 * Mathf.Sin(k * Mathf.Tau / 3), 2 * Mathf.Cos(k * Mathf.Tau / 3), 0));
                turns.Add(turn);
                kinds.Add(kind);
            }
        }
    }

    // Water that is pushed aside has left no tread. The shader tells it from a tail by this angle.
    private const float Aside = Mathf.Pi;

    // Water that a tire or the frame pushes out of its way rises like a wing to each side.
    private void Part(VehicleDynamics m, int i, double dt)
    {
        ref readonly var stir = ref _stirs[i];
        ref readonly var splash = ref _splash[i];
        float speed = (float)stir.Speed, girth = (float)stir.Girth;
        var on = new Vector3(stir.Motion.X, 0, stir.Motion.Z) / Mathf.Max(speed, .01f);
        var left = Vector3.Up.Cross(on);
        // It leaves where the tread cuts into the surface, further ahead the deeper the tire stands.
        var at = stir.At + on * Mathf.Min(.45f, MathF.Sqrt(.7f * (float)stir.Draft));
        // What is pushed ahead goes along with the tire for a moment, so the wing begins at its bow.
        // A rear tire meets water that the front one has parted already.
        float along = i < m.Wheels.Length && !m.Wheels[i].front ? .3f : .55f;
        // A puddle goes up muddy, but its fans carry no pieces of the ground.
        Color colour = default;
        float clear = .45f + .55f * (float)Smooth(.02, .3, stir.Depth);
        var soil = splash.Fan < Least ? default : Spoil.At(at, 1, out colour).In(clear, stir.Depth, ref colour) with { Water = 1 };
        for (int hand = -1; hand <= 1; hand += 2)
        {
            float lean = 1 + .8f * hand * splash.Lean;
            var kick = on * (along * speed) + left * (hand * splash.Out * lean * .95f) + Vector3.Up * (splash.Up * .7f * (.5f + .5f * lean));
            var aim = new Moment(at + left * (hand * .3f * girth), kick, 0, 4 + .9 * speed, clear * splash.Fan * lean * Mathf.Min(3.2f, 1.2f + .11f * speed),
                .45f * splash.Out, Heading(on), .1f, soil with { Air = Beaten(kick) }, colour, 1, Aside);
            if (Stream(4 + 2 * i + (hand + 1) / 2, aim, m.Velocity, dt) && _count[0] + _count[1] == 0) Point(new(-on.X, -on.Z), at, dt);
        }
    }

    // The ring of water that rises round a machine that falls in, and the column that shoots
    // up where it went in. Each entry is a piece of that ring, or of the column, at one moment.
    private const int Ring = 16;
    private readonly (Moment From, Moment To)[] _crown = new (Moment, Moment)[Ring * 18];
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
            _due = Min(_due + dt * 20, 2);
            for (; _due >= 1; _due--) Raise(_dive);
        }
        double closing = _hole * (1 - Exp(-6 * dt)), rising = _surge * (1 - Exp(-6 * dt));
        _hole -= closing;
        _surge += closing - rising;
        double column = 2.2 * rising / dt;
        if (column > .05)
        {
            var up = new Vector3(.45f * _rng.Randfn(), Level(new(0, (float)(2 + 1.15 * _fell) * Bulk, 0), 16).Y, .45f * _rng.Randfn());
            var foot = Lift(_entry, up, column, .9f, 0, 1);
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
            // A machine is longer than wide, so it pushes most of the water to its sides. And no
            // crown rises evenly: a few tongues stand out and other parts hardly leave the water.
            float beside = Mathf.Abs(Mathf.Sin(turn - dive.Heading));
            float uneven = .72f + .45f * beside + .20f * Mathf.Sin(2 * turn + _entry.X) + .16f * Mathf.Sin(3 * turn + _entry.Z) + .12f * Mathf.Sin(5 * turn + 3 * _entry.X) + .05f * _rng.Randfn();
            var up = Level(new(0, (1.3f + .95f * (float)dive.Fall) * uneven * Bulk, 0), 15);
            ring[i] = Lift(dive.At + way * dive.Girth, way * ((1 + .5f * (float)dive.Fall) * (.6f + .6f * beside)) + dive.Motion.LimitLength(16) * .3f + up, dive.Push, 1.1f, turn + Mathf.Pi, dive.Depth) with { Pulse = i * Piece };
        }
        for (int i = 0; i < Ring; i++) Rise(ring[i], ring[(i + 1) % Ring] with { Pulse = (i + 1) * Piece });
    }

    // Once round the ring its pattern starts again.
    private const double Piece = 64.0 / Ring;

    private Moment Lift(Vector3 at, Vector3 kick, double amount, float spread, float heading, double depth)
    {
        var water = Spoil.At(at, 1, out var colour).In(1, depth, ref colour) with { Water = 1 };
        return new(at, kick, _clock, 0, (float)Min(4, amount), spread, Mathf.PosMod(heading, Mathf.Tau), .1f, water, colour, 1, Aside);
    }

    private void Rise(in Moment from, in Moment to)
    {
        _crown[_nextPiece] = (from, to);
        _nextPiece = (_nextPiece + 1) % _crown.Length;
    }
}
