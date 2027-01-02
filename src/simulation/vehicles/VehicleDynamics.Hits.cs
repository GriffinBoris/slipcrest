using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

// What stands and lies on the ground, against the tires and the body. Every push here
// goes both ways and is worked out before the wheels find the ground.
public partial class VehicleDynamics
{
    // The body as a box grown by a radius: half its width, where it begins and ends above
    // level ground, half its length, that radius and how far ahead its middle lies. The
    // underside is the skid plate. A cage has its cab as a second one.
    private readonly record struct Shell(double Wide, double Low, double High, double Long, double Round, double Ahead = 0);
    private static readonly Shell[][] Shells =
    [
        [new(.2, .33, 1.05, 1.02, .18)],
        [new(.5, .25, .95, 1.08, .2)],
        [new(.52, .31, .95, 1.5, .22), new(.5, .8, 1.6, .62, .2, -.1)],
        [new(.47, .22, .93, 1, .2)],
        [new(.95, .36, 1.3, 1.7, .25), new(.7, 1.1, 1.85, .68, .25, -.17)],
        [new(1.08, .44, 1.5, 2.35, .3), new(.85, 1.3, 2.05, .83, .3, -.22)]
    ];
    // Friction of plates and tubes that gouge themselves into stone.
    private const double Gouge = .5;
    // The farthest a part of any machine is from its weight.
    private const double Far = 2.6;

    private readonly LandmarkSolids.Block[] _near = new LandmarkSolids.Block[64];
    // Which of the things below each of them belongs to, and below zero for none.
    private readonly int[] _owner = new int[64];
    private int _nearby;

    // Something loose that the machine may touch, how far it has come in this tick, and the
    // corners that it stands on.
    private struct Thing
    {
        internal Rubble.Stone Stone;
        internal Vector3 Moved;
        internal float Mass;
        internal int Feet;
        internal bool Pushed;
    }
    private const int Corners = 8;
    private readonly Thing[] _things = new Thing[10];
    private readonly Rubble.Foot[] _feet = new Rubble.Foot[10 * Corners];
    private int _known;

    // One direction in which a machine and a solid push each other: what a push of one
    // newton second does to the frame, the hub and the turning wheel, and to a loose
    // thing on the other side. Ease is the speed that it makes on both, and Sum how hard
    // they have pushed so far.
    private struct Line
    {
        internal Vector3 Way, Push, Turn, Whirl, Tilt, Reel;
        internal float Up, Roll, Ease, Sum;
    }

    // A tire or the body on a solid. Room is how far the two may still close in before
    // rim or frame meets it. Until then the rubber gives.
    private struct Touch
    {
        internal int Wheel, Thing;
        internal Vector3 Out, Ahead, Aside, At;
        internal float Room, Squash, Stiff, Damp;
        internal Line Off, Along, Across;
    }
    private readonly Touch[] _touches = new Touch[16];

    // What the solids did to each wheel in this tick, in newton seconds.
    private struct Footing
    {
        internal Vector3 Push, Out, At;
        internal float Load, Closing;
    }
    private readonly Footing[] _footings = new Footing[4];

    private void Meet(SandSimulation sand)
    {
        Array.Clear(_footings);
        if (!Look(sand, Velocity.Length() * _dt)) return;
        var (before, spin) = (Velocity, Spin);
        // A fast machine meets things in steps of a hand's width.
        int steps = 1 + (int)(Velocity.Length() * _dt / .12);
        float h = (float)(_dt / steps);
        var (way, drop) = (Vector3.Zero, Vector3.Down * (float)(Gravity * h));
        for (int step = 0; step < steps; step++)
        {
            int count = Find(sand, way, step * h, h);
            for (int i = 0; i < _known; i++) _things[i].Stone.Velocity += drop;
            for (int pass = 0; pass < 8 && count > 0; pass++)
            {
                for (int k = 0; k < count; k++) Press(ref _touches[k], h);
                // The ground has the last word, so nothing is pushed into it.
                for (int i = 0; i < _known; i++) Bear(sand, i, h);
            }
            for (int k = 0; k < count; k++) Note(_touches[k]);
            way += Velocity * h;
            for (int i = 0; i < _known; i++) Carry(ref _things[i], i, h);
            for (int k = 0; k < _nearby; k++)
                if (_owner[k] >= 0) _near[k] = _near[k] with { At = _near[k].At + Motion(_owner[k], _near[k].At) * h };
        }
        // Its own weight pulls on it again when it flies.
        for (int i = 0; i < _known; i++)
            if (_things[i].Pushed) sand.Rubble!.Knock(_things[i].Stone, drop * steps);
        var torn = (before - Velocity) * Orientation;
        if (torn == default) return;
        Impact = Max(Impact, Min(1, torn.Length() * .085));
        // The seat takes along whoever sits on it. Only arms and belts hold them back.
        torn.Y = Max(0, torn.Y);
        Tug += torn.Length();
        if (Tug > (Caged ? Violent : Clinging)) Crash(before, spin);
    }

    // List what is solid around the machine. What flies there can hit it as well.
    private bool Look(SandSimulation sand, double ahead)
    {
        _known = 0;
        _nearby = sand.Rubble?.Around(Position, (float)(Far + ahead), _near) ?? 0;
        for (int k = 0; k < _nearby; k++) _owner[k] = _near[k].Loose >= 0 && sand.Rubble!.Moves(_near[k].Loose) ? Seize(sand, _near[k].Loose) : -1;
        return _nearby > 0;
    }

    private int Seize(SandSimulation sand, int body)
    {
        for (int i = 0; i < _known; i++)
            if (_things[i].Stone.Body == body) return i;
        if (_known == _things.Length) return -1;
        var stone = sand.Rubble!.Read(body);
        _things[_known] = new() { Stone = stone, Mass = sand.Rubble.Solids.Bodies[body].Mass, Feet = sand.Rubble.Feet(stone, (float)_dt, 0, _feet.AsSpan(_known * Corners, Corners), out _) };
        return _known++;
    }

    private void Bear(SandSimulation sand, int i, float h)
    {
        ref var thing = ref _things[i];
        ref readonly var body = ref sand.Rubble!.Solids.Bodies[thing.Stone.Body];
        for (int k = 0; k < thing.Feet; k++) Rubble.Press(ref thing.Stone, body, ref _feet[i * Corners + k], h);
    }

    private void Carry(ref Thing thing, int i, float h)
    {
        thing.Moved += thing.Stone.Velocity * h;
        foreach (ref var foot in _feet.AsSpan(i * Corners, thing.Feet))
        {
            foot.Room += (thing.Stone.Velocity + thing.Stone.Spin.Cross(foot.Arm)).Dot(foot.Out) * h;
            (foot.Borne, foot.Slid) = (0, default);
        }
    }

    // Whether it stands in something solid.
    private bool Blocked(SandSimulation sand)
    {
        return Look(sand, 0) && Find(sand, default, 0, .001f) > 0;
    }

    // Every place where the machine meets a solid within the next step.
    private int Find(SandSimulation sand, Vector3 way, float since, float h)
    {
        int count = 0;
        var basis = Orientation;
        ref readonly var hub = ref Hubs[_kind];
        for (int i = 0; i < _wheels.Length; i++)
        {
            var w = _wheels[i];
            double rise = Clamp(w.compression + w.hop * since, -w.sag, w.travel);
            var arm = basis * w.anchor + basis.Y * (float)rise;
            var motion = Velocity + Spin.Cross(arm) + Path(w) * (float)w.hop;
            var at = Position + way + arm + Spin.Cross(arm) * since;
            var axle = basis.X.Rotated(basis.Y, (float)w.steer);
            float radius = (float)w.radius, wide = (float)w.width * .5f, far = radius + motion.Length() * h;
            for (int k = 0; k < _nearby && count < _touches.Length; k++)
            {
                ref readonly var solid = ref _near[k];
                float reach = far + solid.Reach;
                if (at.DistanceSquaredTo(solid.At) > reach * reach) continue;
                float squash = solid.Meet(at, axle, radius, wide, wide * .65f, out var n);
                var foot = at - n * radius;
                float opening = n.Dot(motion - Motion(_owner[k], foot));
                if (squash <= opening * h || Fell(sand, k, foot - Position - way, n)) continue;
                double weight = w.spring * w.sag, flat = hub.Flat * w.area, stiff = weight / flat;
                // As on the ground, a folded sidewall gives little of a blow back.
                double pack = Folded * Max(0, squash - 2 * flat) * Clamp(opening * 3, 0, 1);
                double share = squash >= 0 ? 1 : 1 - squash / (opening * h);
                float turned = n.Dot(axle);
                var ahead = axle.Cross(n);
                float rolls = ahead.Length();
                ahead = rolls > .1f ? ahead / rolls : basis.Z.Slide(n).Normalized();
                ref var t = ref _touches[count++];
                t = new()
                {
                    Wheel = i, Thing = Owner(sand, k), Out = n, Ahead = ahead, Aside = n.Cross(ahead), At = foot,
                    Room = (float)Mathf.Lerp(Rim * radius, .6 * wide, Abs(turned)) - squash,
                    Squash = (float)(squash - pack), Stiff = (float)stiff, Damp = (float)(.8 * Sqrt(stiff * hub.Mass) * share)
                };
                // The hub gives way along its leg until that has no more room. From
                // then on the frame takes all of it.
                Draw(sand, t, ref t.Off, arm, n, true);
                double lift = w.hop + Load(t, opening, h) * t.Off.Up / hub.Mass;
                bool free = rise + lift * h < w.travel;
                if (!free) Draw(sand, t, ref t.Off, arm, n, false);
                Draw(sand, t, ref t.Along, arm - n * radius, t.Ahead, free);
                Draw(sand, t, ref t.Across, arm - n * radius, t.Aside, free);
                t.Along.Roll = -radius * rolls;
                t.Along.Ease += (float)(t.Along.Roll * t.Along.Roll / Flywheel(w.front));
            }
        }
        foreach (ref readonly var shell in Shells[_kind].AsSpan())
        {
            var body = new LandmarkSolids.Block(Position + way + basis.Y * (float)((shell.Low + shell.High) / 2 - Com) + basis.Z * (float)shell.Ahead, basis,
                new((float)(shell.Wide - shell.Round), (float)((shell.High - shell.Low) / 2 - shell.Round), (float)(shell.Long - shell.Round)), (float)shell.Round);
            for (int k = 0; k < _nearby && count < _touches.Length; k++)
            {
                ref readonly var solid = ref _near[k];
                float reach = body.Reach + solid.Reach + Velocity.Length() * h;
                if (body.At.DistanceSquaredTo(solid.At) > reach * reach) continue;
                float room = -solid.Meet(body, out var n, out var point);
                var arm = point - Position - way;
                var motion = Velocity + Spin.Cross(arm) - Motion(_owner[k], point);
                if (room + n.Dot(motion) * h >= 0 || Fell(sand, k, arm, n)) continue;
                var ahead = motion.Slide(n).Normalized();
                if (ahead == default) ahead = basis.Z.Slide(n).Normalized();
                ref var t = ref _touches[count++];
                t = new() { Wheel = -1, Thing = Owner(sand, k), Out = n, Ahead = ahead, Aside = n.Cross(ahead), At = point, Room = room };
                Draw(sand, t, ref t.Off, arm, n, false);
                Draw(sand, t, ref t.Along, arm, t.Ahead, false);
                Draw(sand, t, ref t.Across, arm, t.Aside, false);
            }
        }
        return count;
    }

    private int Owner(SandSimulation sand, int k) => _owner[k] >= 0 || _near[k].Loose < 0 || sand.Rubble!.Stands(_near[k].Loose) ? _owner[k] : _owner[k] = Seize(sand, _near[k].Loose);

    // What a metre of thickness makes fly along of a trunk that bursts, in kilograms.
    private const double Chunk = 70;

    // A tree takes the work that breaks it out of the machine in one blow, and the piece that
    // was hit flies along. A trunk is as high as the machine, so the blow goes through the height
    // of its weight, and a bike does not go over its bars. One that stands it is a wall.
    private bool Fell(SandSimulation sand, int k, Vector3 arm, Vector3 n)
    {
        int tree = _near[k].Loose;
        if (tree < 0 || !sand.Rubble!.Stands(tree)) return false;
        var (trunk, thick, wood) = (_near[k].Turn.Y, 2 * _near[k].Radius, sand.Rubble.Solids.Bodies[tree].Wood!);
        (arm, n) = (arm.Slide(trunk), n.Slide(trunk).Normalized());
        var turn = Orientation * ((arm.Cross(n) * Orientation) / Build);
        double ease = 1 / Mass + arm.Cross(n).Dot(turn), pace = -(Velocity + Spin.Cross(arm)).Dot(n);
        double work = wood.Work(thick), left = pace * pace - 2 * ease * work;
        if (pace <= 0 || left <= 0) return false;
        double rest = Sqrt(left), chunk = wood.Burst > 0 ? Chunk * thick * thick : 0;
        double push = (pace - rest) / ease + (rest > wood.Gives ? rest * chunk / (ease * chunk + 1) : 0);
        Velocity += n * (float)(push / Mass);
        Spin += turn * (float)push;
        // It goes down beside the machine, on the side where it stood before its middle.
        var aside = Vector3.Up.Cross(n);
        sand.Rubble.Fell(tree, (aside * (arm.Dot(aside) < 0 ? -1.2f : 1.2f) - n).Normalized() * (float)pace, (float)work, (float)rest);
        // Nothing of it is in the way any more until the next tick finds it where it is then.
        for (int i = 0; i < _nearby; i++)
            if (_near[i].Loose == tree) _near[i] = _near[i] with { At = Vector3.Inf };
        return true;
    }

    // How fast a loose thing moves at a place.
    private Vector3 Motion(int thing, Vector3 at)
    {
        if (thing < 0) return default;
        ref readonly var what = ref _things[thing];
        return what.Stone.Velocity + what.Stone.Spin.Cross(at - what.Stone.At - what.Moved);
    }

    // Work out what a push in one direction does. With a free hub the leg takes
    // over what points along it.
    private void Draw(SandSimulation sand, in Touch t, ref Line line, Vector3 arm, Vector3 way, bool free)
    {
        line = new() { Way = way, Up = free ? way.Dot(Path(_wheels[t.Wheel])) : 0 };
        line.Push = way - Orientation.Y * line.Up;
        line.Turn = arm.Cross(way);
        line.Whirl = Orientation * ((arm.Cross(line.Push) * Orientation) / Build);
        line.Ease = line.Push.LengthSquared() / (float)Mass + line.Turn.Dot(line.Whirl);
        if (t.Wheel >= 0) line.Ease += line.Up * line.Up / (float)Hubs[_kind].Mass;
        if (t.Thing < 0) return;
        ref readonly var thing = ref _things[t.Thing];
        ref readonly var body = ref sand.Rubble!.Solids.Bodies[thing.Stone.Body];
        line.Tilt = (t.At - thing.Stone.At - thing.Moved).Cross(way);
        line.Reel = thing.Stone.Turn * ((line.Tilt * thing.Stone.Turn) / body.Build);
        line.Ease += 1 / body.Mass + line.Tilt.Dot(line.Reel);
    }

    private float Speed(in Touch t, in Line line)
    {
        float speed = line.Way.Dot(Velocity) + line.Turn.Dot(Spin);
        if (t.Wheel >= 0) speed += line.Up * (float)_wheels[t.Wheel].hop + line.Roll * (float)_wheels[t.Wheel].speed;
        if (t.Thing >= 0) speed -= line.Way.Dot(_things[t.Thing].Stone.Velocity) + line.Tilt.Dot(_things[t.Thing].Stone.Spin);
        return speed;
    }

    private void Push(in Touch t, ref Line line, float sum)
    {
        float more = sum - line.Sum;
        line.Sum = sum;
        Velocity += line.Push * (more / (float)Mass);
        Spin += line.Whirl * more;
        if (t.Wheel >= 0)
        {
            _wheels[t.Wheel].hop += line.Up * more / Hubs[_kind].Mass;
            if (line.Roll != 0) _wheels[t.Wheel].speed += line.Roll * more / Flywheel(_wheels[t.Wheel].front);
        }
        if (t.Thing < 0) return;
        ref var thing = ref _things[t.Thing];
        thing.Stone.Velocity -= line.Way * (more / thing.Mass);
        thing.Stone.Spin -= line.Reel * more;
        thing.Pushed |= more != 0;
    }

    // The push that leaves the rubber as far folded at the end of the step as it
    // bears, and rim or frame not inside the solid. Free is how fast both would part without it.
    private float Load(in Touch t, float free, float h)
    {
        float give = h * (t.Stiff * h + t.Damp);
        float soft = (h * t.Stiff * t.Squash - give * free) / (1 + give * t.Off.Ease);
        // What is already inside comes out slowly.
        float hard = -(free + (t.Room > 0 ? t.Room / h : Max(t.Room * .2f / h, -1))) / t.Off.Ease;
        return Max(0, Max(soft, hard));
    }

    private void Press(ref Touch t, float h)
    {
        Push(t, ref t.Off, Load(t, Speed(t, t.Off) - t.Off.Sum * t.Off.Ease, h));
        double hold = t.Wheel < 0 ? Gouge * t.Off.Sum : Compounds[Tread == 1 && _wheels[t.Wheel].front ? 0 : Tread].Firm * Purchase(t.Off.Sum / h) * h;
        // What the weight is about to do in this tick belongs to it, or a machine on
        // the side of a boulder creeps down.
        var falling = Vector3.Down * (float)(Gravity * _dt);
        float a = t.Along.Sum - (Speed(t, t.Along) + falling.Dot(t.Ahead)) / t.Along.Ease;
        float b = t.Across.Sum - (Speed(t, t.Across) + falling.Dot(t.Aside)) / t.Across.Ease;
        double size = Hypot(a, b);
        float share = size > hold ? (float)(hold / size) : 1;
        Push(t, ref t.Along, a * share);
        Push(t, ref t.Across, b * share);
    }

    private void Note(in Touch t)
    {
        if (t.Wheel < 0 || t.Off.Sum <= 0) return;
        ref var f = ref _footings[t.Wheel];
        f.Push += t.Out * t.Off.Sum + t.Ahead * t.Along.Sum + t.Aside * t.Across.Sum;
        f.Out += t.Out * t.Off.Sum;
        f.At += t.At * t.Off.Sum;
        f.Load += t.Off.Sum;
        f.Closing = Max(f.Closing, t.Off.Sum * t.Off.Ease);
    }

    // A wheel that only stands on a stone stands all the same.
    private void Stand()
    {
        if (_nearby == 0) return;
        for (int i = 0; i < _wheels.Length; i++)
        {
            ref readonly var f = ref _footings[i];
            if (f.Load <= 0) continue;
            var w = _wheels[i];
            w.strike = Max(w.strike, Smooth(2, 8, f.Closing));
            _hanging -= f.Push / (float)_dt;
            if (w.contact) continue;
            ++Contacts;
            if (w.front) ++Fronts;
            Surface += f.Out.Normalized();
            LandingSpeed = Max(LandingSpeed, f.Closing);
            w.contact = true;
            w.previous = w.hit = f.At / f.Load;
            w.force = Min(f.Load / _dt, 25 * _rest);
        }
    }
}
