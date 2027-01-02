using Godot;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Rendering.Effects;

public partial class WheelSpray
{
    // One moment of throwing. Two in a row span a strip of sheet, and roost.gdshader
    // works out where its grains have flown since.
    private readonly record struct Moment(Vector3 At, Vector3 Kick, double Born, double Pulse,
        float Amount, float Spread, float Heading, float Width, Spoil Soil, Color Colour, float Wet, float Tread);

    // A strip hands its pulse on to the next one, so it is kept on the grid that Pair() keeps.
    private const double Step = 1 / 60.0, Longest = 2.2, Lug = 64 / 4095.0, Follow = 8, Sheds = 40;
    // One strip in so many carries a curtain. Matches roost.gdshaderinc.
    private const int Curtain = 3;
    // A stream for the tread of each tire. In water every tire and the frame also throw one
    // to each side.
    private const int Reach = 136, Streams = 4 + 2 * VehicleDynamics.Stirrers, Capacity = 4 * Reach + 640;
    private readonly Moment[] _moments = new Moment[Streams * Reach];
    // Moments released by each stream, and the pulse of its lugs.
    private readonly int[] _count = new int[Streams];
    private readonly double[] _pulse = new double[Streams], _began = new double[Streams];
    // How much is on its way up, how fast the throw opens to the sides, and the angle behind
    // the lowest point of the tire at which the tread leaves the ground.
    private readonly double[] _carried = new double[Streams], _open = new double[Streams], _tread = new double[4];
    private readonly bool[] _throws = new bool[Streams];
    private readonly (double From, double To, double Share)[] _burst = new (double, double, double)[Streams];
    private Vector3 _middle, _drift;
    private Vector4 _body;
    private Vector2 _axis = Vector2.Down;
    private Lay _lay;

    private readonly Stir[] _stirs = new Stir[VehicleDynamics.Stirrers];
    // The share of water in what a tire throws, and how water leaves it.
    private readonly float[] _drops = new float[4];
    // How much of that water its lugs kick back. The rest only clings to the tread and climbs it.
    private readonly float[] _kicks = new float[4];
    private readonly Splash[] _splash = new Splash[VehicleDynamics.Stirrers];
    private readonly ShaderMaterial[] _slices = new ShaderMaterial[5];
    // The surf is drawn at 0 to 2 and would cover the plume.
    private const int Order = 3;
    private ArrayMesh? _sheet, _leanSheet;

    // A plume has depth, so it is drawn as fins that stand along it for an eye beside it
    // and as curtains that stand across it for an eye behind. In a fin X runs along the
    // strip, in a curtain across the tire. Y is how high a grain left. Z is the place of a
    // fin across the tire, or 2 for the curtain. UV holds the share of the soil in this
    // slice and marks the one that casts the shade. Each slice is drawn as a whole after
    // the one before, or the seams of the strips show.
    private ArrayMesh SheetMesh(bool lean)
    {
        ref var mesh = ref lean ? ref _leanSheet : ref _sheet;
        if (mesh != null) return mesh;
        mesh = new ArrayMesh();
        float[] fins = lean ? [0] : [-.5f, .5f];
        foreach (float z in fins) Slice(mesh, z, 1, lean ? 6 : 10, 1f / fins.Length, z == fins[0]);
        Slice(mesh, 2, 4, lean ? 5 : 8, 1, true);
        Loose(mesh, lean ? 7 : 20, "grains", 3);
        Loose(mesh, lean ? 9 : 22, "veil", 4);
        return mesh;
    }

    private void Slice(ArrayMesh mesh, float z, int columns, int rows, float part, bool shades)
    {
        int wide = columns + 1;
        var vertices = new Vector3[wide * (rows + 1)];
        var share = new Vector2[vertices.Length];
        var indices = new List<int>();
        for (int n = 0; n < vertices.Length; n++)
        {
            vertices[n] = new(n % wide / (float)columns, n / wide / (float)rows, z);
            share[n] = new(part, shades ? 1 : 0);
            // Both triangles start in the same corner, which carries the number of the row.
            if (n % wide < columns && n / wide < rows) indices.AddRange([n, n + 1, n + wide + 1, n, n + wide + 1, n + wide]);
        }
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = vertices;
        arrays[(int)Mesh.ArrayType.TexUV] = share;
        arrays[(int)Mesh.ArrayType.Index] = indices.ToArray();
        int layer = mesh.GetSurfaceCount();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        mesh.SurfaceSetMaterial(layer, _slices[layer] ??= Material("roost", Order + layer));
    }

    // Pinches of soil that fly on their own, each the smallest triangle around a circle.
    // grains.gdshader places them. UV.y stays zero, so they cast no shade.
    private void Loose(ArrayMesh mesh, int count, string name, int slot)
    {
        var corners = new Vector3[3 * count];
        var turns = new Vector2[corners.Length];
        var chances = new Vector2[corners.Length];
        for (int n = 0; n < corners.Length; n++)
        {
            corners[n] = new(2 * Mathf.Sin(n % 3 * Mathf.Tau / 3), 2 * Mathf.Cos(n % 3 * Mathf.Tau / 3), 0);
            turns[n] = new((n / 3 + .5f) / count, 0);
            chances[n] = new((n / 3 + .5f) / count, 1f / count);
        }
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = corners;
        arrays[(int)Mesh.ArrayType.TexUV] = turns;
        arrays[(int)Mesh.ArrayType.TexUV2] = chances;
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        mesh.SurfaceSetMaterial(mesh.GetSurfaceCount() - 1, _slices[slot] ??= Material(name, Order + 3));
    }

    // What one tire tears loose: litres a second, what the tread itself shears of that, how
    // the highest of it leaves and how fast it opens to the sides.
    private readonly record struct Cut(double Litres, double Torn, Vector3 Kick, double Spread);

    // How much of the way up the soil goes along with the wheel. Matches roost.gdshaderinc.
    private const float Rising = .4f;
    // The lugs shoot to the sides too, and that is most of what an eye behind the machine sees.
    private const double Opens = .7;

    /// <summary>Works out what every tire throws now, from how it moves over the ground
    /// alone. Returns from 0 to 1 how hard the busiest tread shears.</summary>
    public double LoadedWheels(VehicleDynamics m, SandSimulation sand)
    {
        double shear = 0;
        m.Stirs(sand, _stirs);
        _rained = sand.Rained(m.Position.X, m.Position.Z);
        for (int i = 0; i < _stirs.Length; i++) _splash[i] = Splash.From(_stirs[i]);
        var heart = m.Position + Vector3.Up * .3f;
        _body = new(heart.X, heart.Y, heart.Z, .8f + .75f * Abs((float)m.Wheels[0].anchor.X));
        _dive = Plunge(m);
        for (int i = 0; i < m.Wheels.Length; i++)
        {
            var tire = m.Wheels[i];
            _cut[i] = default;
            _amount[i] = _tread[i] = 0;
            bool stands = tire.contact && tire.force >= 5, wet = _stirs[i].Draft > 0;
            _drops[i] = !wet ? 0 : stands ? (float)Smooth(.003, .13, _stirs[i].Depth) : 1;
            // Every tread that turns in water carries some of it up and sheds it, even if it only rolls.
            double climbs = .4 * Smooth(1.5, 9, Abs(tire.speed * tire.radius)) * Smooth(.015, .12, _stirs[i].Draft), jet = Max(_splash[i].Jet, climbs);
            _kicks[i] = (float)(_splash[i].Jet / Max(jet, 1e-6));
            if (!stands)
            {
                // A tire that swims still throws water.
                _amount[i] = jet;
                if (wet) Settle(i, _stirs[i].At, 1);
                else _contact[i] = null;
                continue;
            }
            var back = m.Orientation.Z.Slide(Vector3.Up).Normalized() * -Sign((float)tire.speed);
            var at = Below(m, tire) + Vector3.Up * (float)tire.sink;
            // The tread leaves the ground behind the lowest point of the tire.
            _tread[i] = Acos(1 - Min(tire.sink, tire.radius) / tire.radius);
            at += back * (float)(tire.radius * Sin(_tread[i]));
            if (m.RutDepth > .16 && !tire.front)
            {
                double deep = Smooth(.16, .65, m.RutDepth);
                at += back * (float)(tire.radius * .34 * deep);
                at.Y += (float)(deep * tire.radius * 1.16);
                at.Y = (float)Max(at.Y, sand.Height(at.X, at.Z, m.Position.Y) + .033);
            }
            if (wet) at.Y = Max(at.Y, _stirs[i].At.Y);
            Settle(i, at, Max(tire.moisture, _rained));
            _cut[i] = Shear(m, tire, _soil[i]);
            _amount[i] = double.Lerp(_cut[i].Litres / 6, jet, _drops[i]);
            shear = Max(shear, 1 - Exp(-_cut[i].Torn / 9));
        }
        return shear;
    }

    // The tread shears the ground that it slips over, ahead and to the side, and its knobs carry
    // more of that off the faster it turns. What it tears loose leaves with a share of the speed
    // of the tread. At the foot that is no more than the slip. Higher up the tire it rises and
    // goes along with the wheel. A tire that rolls only pushes a little out of its way.
    private static Cut Shear(VehicleDynamics m, Tire tire, in Spoil soil)
    {
        double lift = soil.Lift, rim = tire.speed * tire.radius, slip = Abs(tire.shear), pace = rim - tire.shear, side = tire.lateral_slip;
        double going = Abs(pace), chord = 2 * Sqrt(Max(0, tire.sink * (2 * tire.radius - tire.sink)));
        // It finds no more ground than it rolls over or than falls in behind it. Under a tire
        // that hardly slips the ground holds together.
        double fed = slip * (going + .5) / (going + .5 + slip / 3), carried = .33 * Abs(rim), loose = Smooth(.4, 4, slip);
        // Only a tread that turns can fling. One that brakes pushes what it shears along the ground,
        // and a locked one throws nothing.
        double flung = rim * tire.shear > 0 ? 1 : Abs(rim) / (Abs(rim) + slip + .01);
        // A tire over bare rock has nothing to throw.
        double torn = tire.roost.IsZeroApprox() ? 0 : 500 * tire.sink * tire.width * loose * (fed + carried) * flung * flung;
        double shoved = 250 * tire.sink * chord * Abs(side) * Min(1, 2 * tire.loose + tire.moisture);
        double rolled = 45 * tire.sink * tire.width * tire.loose * going + 40 * tire.width * tire.loose * tire.strike;
        double litres = torn + shoved + rolled;
        if (litres < .1) return default;
        double angle = Angle(slip, going, soil.Sticky);
        // Only a tire that digs a hole and does not get out of it has a wall behind it.
        double stuck = slip / (slip + 4 * going + .1);
        angle = Min(1.4, angle + m.RutDepth / tire.radius * stuck * stuck);
        var ahead = m.Orientation.Z.Slide(Vector3.Up).Normalized();
        var left = m.Orientation.X.Slide(Vector3.Up).Normalized();
        var tread = Tread(ahead, rim, pace, angle, lift) + left * (float)(lift * side);
        var flank = left * (float)(1.2 * side) + ahead * (float)(.2 * pace) + Vector3.Up * (float)(.6 + .55 * Abs(side));
        var bow = ahead * (float)(.15 * pace) + Vector3.Up * (float)(.4 + .09 * going + 2.5 * tire.strike);
        double spread = torn * (.5 + Opens * tread.Length()) + shoved * (1 + .15 * Abs(side)) + rolled * (.9 + .04 * going + 3 * tire.strike);
        return new(litres, torn, (tread * (float)torn + flank * (float)shoved + bow * (float)rolled) / (float)litres, spread / litres);
    }

    // The machine has moved on since the tire last felt the ground, at speed by half a metre.
    private static Vector3 Below(VehicleDynamics m, Tire tire)
    {
        var way = m.Velocity.Normalized();
        var hub = m.Position + m.Orientation * (tire.anchor + Vector3.Up * (float)tire.compression);
        return tire.hit + way * Mathf.Clamp((hub - tire.hit).Dot(way), 0, .02f * m.Velocity.Length());
    }

    // How far behind the lowest point of the tire the tread lets go. A tire that spins on the
    // spot shoots the soil out flat. The more it rolls the more it packs between its knobs and
    // carries up, and mud clings longest. So a fast machine throws steeply and a start stays low.
    private static double Angle(double slip, double going, double sticky)
    {
        double rolls = going / (going + slip + .1);
        return Min(1.35, .5 + (.75 + .9 * sticky) * rolls * rolls);
    }

    // How fast the tread moves over the ground at this angle behind the lowest point of its
    // tire, and the share of that which the soil or the water takes on.
    private static Vector3 Tread(Vector3 ahead, double rim, double pace, double angle, double lift) =>
        ahead * (float)(lift * (pace - rim * Cos(angle))) + Vector3.Up * (float)(lift * Abs(rim) * Sin(angle));

    private void Settle(int i, Vector3 at, double moisture)
    {
        Place(i, at);
        _soil[i] = Spoil.At(at, moisture, out _colour[i]).In(_drops[i], _stirs[i].Depth, ref _colour[i]);
    }

    private void Place(int i, Vector3 at)
    {
        _origin[i] = _contact[i] is Vector3 last && last.DistanceSquaredTo(at) <= 25 ? last : at;
        _contact[i] = at;
    }

    public Vector3 Source(VehicleDynamics m, int i, double side, double age)
    {
        var edge = m.Orientation.X * (float)(side * m.Wheels[i].width * .52);
        return _contact[i].GetValueOrDefault().Lerp(_origin[i], (float)age) + edge;
    }

    // The simulation throws every tick with its own chance. A sheet follows the middle of
    // it and leaves the scatter to the pattern in its grains.
    private void Release(VehicleDynamics m, int i, double dt)
    {
        double amount = i < m.Wheels.Length && _contact[i].HasValue ? _amount[i] : 0;
        var aim = default(Moment);
        if (amount >= Least)
        {
            var tire = m.Wheels[i];
            var (_, _, kick, spread) = _cut[i];
            if (_drops[i] > 0)
            {
                // The water moves too, so what counts is how much faster than it the lugs run.
                double rim = tire.speed * tire.radius;
                var ahead = m.Orientation.Z.Slide(Vector3.Up).Normalized();
                kick = kick.Lerp(Tread(ahead, rim, rim - _stirs[i].Slip, Angle(Abs(_stirs[i].Slip), Abs(rim - _stirs[i].Slip), 0), _soil[i].Lift * Mathf.Lerp(.5f, 1, _kicks[i])), _drops[i]);
                spread = double.Lerp(spread, .5 + Opens * kick.Length(), _drops[i]);
            }
            // The knobs of a wheel that turns back throw ahead.
            float heading = Heading(tire.speed < 0 ? -m.Orientation.Z : m.Orientation.Z);
            aim = new(Steady(m, i, _contact[i]!.Value, dt), kick, 0, 5 + .55 * Abs(tire.shear) + .5 * m.Velocity.Length(), Most * (float)Tanh(amount * _soil[i].Thick / Most), (float)spread,
                heading, (float)tire.width, _soil[i] with { Air = Beaten(kick) }, _colour[i], (float)tire.moisture, (float)_tread[i]);
        }
        if (!Stream(i, aim, m.Velocity, dt)) return;
        // The plume points from the tire to where its soil falls behind.
        Point(new(_kick[i].X - m.Velocity.X, _kick[i].Z - m.Velocity.Z), Newest(i).At, dt);
        if (_contact[i].HasValue) Shed(m, i, dt, Newest(i));
    }

    // On rough ground the spot a tire stands on jumps to and fro across its tread. A sheet
    // laid along the jumps would hang in folds and look like bars from beside it.
    private Vector3 Steady(VehicleDynamics m, int i, Vector3 at, double dt)
    {
        if (!_throws[i]) return at;
        var side = m.Orientation.X.Slide(Vector3.Up).Normalized();
        var path = Newest(i).At + (m.Velocity + m.Spin.Cross(at - m.Position)) * (float)dt;
        return at + side * ((path - at).Dot(side) * (float)Exp(-dt * Follow));
    }

    private const float Least = .012f;

    // Water that leaves slowly stays whole. The faster it leaves, the more air tears it up.
    private static float Beaten(Vector3 kick) => (float)Smooth(1.5, 5.5, kick.Length());

    private static float Heading(Vector3 nose) => Mathf.PosMod(Mathf.Atan2(nose.X, nose.Z), Mathf.Tau);

    private void Point(Vector2 way, Vector3 at, double dt)
    {
        if (way.LengthSquared() > .25f) _axis = _axis.Lerp(way.Normalized(), (float)(1 - Exp(-dt * 12))).Normalized();
        _middle = at + new Vector3(_axis.X, .5f, _axis.Y) * 1.2f;
    }

    // Goes on with one stream. Aim says how it throws now, with the lugs a second as its
    // pulse, and motion how fast it moves along. False when nothing leaves.
    private bool Stream(int i, Moment aim, Vector3 motion, double dt)
    {
        if (!_throws[i])
        {
            if (aim.Amount < Least) return false;
            (_began[i], _kick[i], _open[i], _carried[i]) = (_clock, aim.Kick, aim.Spread, aim.Amount);
        }
        // What lets go of the ground still sheds what it carries for a moment, so a tire that
        // hops leaves neither a gap nor an edge.
        if (aim.Amount < Least) aim = Newest(i) with { At = Newest(i).At + motion * (float)dt, Amount = 0 };
        _carried[i] = double.Lerp(_carried[i], aim.Amount, 1 - Exp(-dt * Sheds));
        _throws[i] = _carried[i] >= Least;
        if (!_throws[i]) return false;
        double follow = 1 - Exp(-dt * Follow);
        _kick[i] = _kick[i].Lerp(aim.Kick, (float)follow);
        _open[i] = double.Lerp(_open[i], aim.Spread, follow);
        _pulse[i] += dt * aim.Pulse;
        // No two lugs find the same grip, so the plume is uneven. It swells when it starts.
        double grip = 1 + .05 * Sin(_pulse[i] * .53 + i) + .04 * Sin(_pulse[i] * 1.31 + 2 * i) + .03 * Sin(_pulse[i] * 2.7);
        // Water breaks off in bursts, and no two last equally long.
        ref var burst = ref _burst[i];
        burst.Share += dt * (5 + 14 * burst.To);
        if (burst.Share >= 1) burst = (burst.To, _rng.Randf(), 0);
        double wild = (double.Lerp(burst.From, burst.To, burst.Share * burst.Share * (3 - 2 * burst.Share)) - .5) * aim.Soil.Water;
        // The newest moment stays with the tire until its strip is long enough. Water flies
        // in larger pieces than soil and gets by with half as many.
        bool follows = _count[i] > 1 && _clock - _moments[Slot(i, _count[i] - 2)].Born < Step * (1 + aim.Soil.Water);
        bool starts = _count[i] == 0 || _began[i] == _clock || _clock - Newest(i).Born > .1;
        // A strip has room for a small climb on the tread.
        float tread = starts ? aim.Tread : _moments[Slot(i, _count[i] - (follows ? 2 : 1))].Tread;
        // A tread carries its soil along, so one ground goes over into the next. Where sand and soil
        // lie in patches the strips of a slice would not join otherwise.
        float fresh = (float)(1 - Exp(-dt * 7));
        var now = aim with
        {
            Soil = starts ? aim.Soil : Newest(i).Soil.Toward(aim.Soil, fresh), Colour = starts ? aim.Colour : Newest(i).Colour.Lerp(aim.Colour, fresh),
            Tread = tread + Mathf.Clamp(aim.Tread - tread, -.08f, .08f),
            Kick = _kick[i] * (float)(grip * (1 + .55 * wild)), Born = _clock, Pulse = Round(_pulse[i] / Lug) * Lug,
            Amount = (float)(_carried[i] * Smooth(-.03, .24, _clock - _began[i]) * (1 + 1.3 * wild)), Spread = (float)_open[i]
        };
        if (follows) Newest(i) = now;
        else
        {
            if (starts)
                Keep(i, now with { At = now.At - motion * (float)Min(dt, .05), Born = _clock - Min(dt, .05), Pulse = now.Pulse - 3 * Lug, Amount = 0 });
            Keep(i, now);
        }
        return true;
    }

    // More soil than this hides everything behind it, and no throw opens faster. They match
    // MOST and WIDEST in roost.gdshaderinc.
    private const float Most = 16, Widest = 16;
    private static Vector3 Level(Vector3 speed, float most) => speed / Mathf.Sqrt(1 + speed.LengthSquared() / (most * most));
    private static int Slot(int stream, int n) => stream * Reach + n % Reach;
    private ref Moment Newest(int i) => ref _moments[Slot(i, _count[i] - 1)];
    private void Keep(int i, in Moment moment) => _moments[Slot(i, _count[i]++)] = moment;

    /// <summary>The start of a grain in a sheet: how high it leaves, from 0 to 1, and
    /// how far to the side, from -1 to 1. Matches roost.gdshaderinc.</summary>
    private static Vector3 Leave(in Moment r, float high, float side)
    {
        var ahead = new Vector3(Mathf.Sin(r.Heading), 0, Mathf.Cos(r.Heading));
        var v = r.Kick - ahead * (r.Kick.Y * Rising * (1 - high * high));
        v += new Vector3(ahead.Z, 0, -ahead.X) * (side * r.Spread * Mathf.Lerp(.55f, 1, high));
        v.Y = r.Kick.Y * Mathf.Lerp(.04f, 1, high);
        return v;
    }

    private void DrawSheets(SandSimulation sand, double dt)
    {
        var air = sand.AirAt(_previous);
        _drift += air * (float)(.51 * dt);
        Aim(new(air * .35f, _middle, _axis, _drift, _body));
        Sheets.Clear();
        Lumps.Clear();
        Water.Clear();
        Falls.Clear();
        Span<float> row = stackalloc float[SprayBatch.Stride];
        // What the frame and the front tires throw lies behind the rest for a camera that follows,
        // and so does the newest strip of each stream.
        for (int i = 0; i < _crown.Length; i++)
            if (_crown[i].To.Amount > 0) Strip(row, _crown[i].From, _crown[i].To, false, Falls);
        for (int i = Streams - 1; i >= 0; i--)
            for (int n = _count[i] - 1; n >= Max(1, _count[i] - Reach + 2); n--)
                Strip(row, _moments[Slot(i, n - 1)], _moments[Slot(i, n)], n % Curtain == 0, Water);
        Sheets.Draw();
        Lumps.Draw();
        Water.Draw();
        Falls.Draw();
    }

    private void Strip(Span<float> row, in Moment a, in Moment b, bool curtain, SprayBatch splash)
    {
        double age = _clock - a.Born, step = b.Born - a.Born;
        float water = b.Soil.Water;
        // The highest drops of water rain down long after its patches are mist. See splash.gdshader.
        if (age > Mathf.Lerp(Longest, 2, water) || a.Amount + b.Amount <= 0 || step > .1 || a.At.DistanceSquaredTo(b.At) > 25) return;
        if (age > Mathf.Lerp(.35f, .15f, water) + .34f * Max(a.Kick.Y, b.Kick.Y) || Sheets.Full || Lumps.Full || splash.Full) return;
        (row[0], row[1], row[2], row[3]) = (a.At.X, a.At.Y, a.At.Z, (float)age);
        // Lugs and the place on the tread are whole steps of what the shaders keep of them, so the
        // next strip begins where this one ends.
        int tread = Byte(a.Tread / Mathf.Pi), climbs = Clamp(Byte(b.Tread / Mathf.Pi) - tread, -8, 7) + 8;
        int heading = (int)Round(a.Heading / Tau * 4095), turns = ((int)Round(b.Heading / Tau * 4095) - heading + 4095 + 2047) % 4095 - 2047;
        (row[4], row[5], row[6], row[7]) = (b.At.X, b.At.Y, b.At.Z,
            (float)(Round(step / .1 * 4095) * 4096 + Clamp(Round((b.Pulse - a.Pulse) / Lug), 0, 255) * 16 + climbs));
        (row[8], row[9], row[10], row[11]) = (a.Kick.X, a.Kick.Y, a.Kick.Z, SprayBatch.Pair(a.Pulse / 64 % 1, a.Heading / Tau));
        var fresh = Fresh(b);
        SprayBatch.Paint(row, new(b.Kick.X, b.Kick.Y, b.Kick.Z, SprayBatch.Pair(a.Amount / Most, b.Amount / Most)),
            Bytes(a.Spread / Widest, b.Spread / Widest, 0) + tread, SprayBatch.Four(b.Soil.Grain / .02f, b.Soil.Sticky, b.Soil.Flat, b.Soil.Hard), Bytes(fresh.R, fresh.G, fresh.B),
            (Byte(.5f * Max(b.Wet, water) + .5f * water) * 65536 + (Clamp(turns, -128, 127) + 128) * 256 + Byte(b.Width)) * (curtain ? -1 : 1));
        // Soil flies as a sheet and water as torn patches. A puddle throws both.
        if (water > .1f)
        {
            var drops = splash.Add();
            Weigh(row, drops, a, b, water);
            drops[17] = b.Soil.Air;
        }
        if (water > .85f) return;
        Weigh(row, Sheets.Add(), a, b, 1 - water);
        // Fine sand has no pieces.
        if (b.Soil.Grain > .0021f) Weigh(row, Lumps.Add(), a, b, 1 - water);
    }

    private static void Weigh(ReadOnlySpan<float> row, Span<float> copy, in Moment a, in Moment b, double share)
    {
        row.CopyTo(copy);
        copy[15] = SprayBatch.Pair(share * a.Amount / Most, share * b.Amount / Most);
    }

    /// <summary>What a whole plume shares: the wind in it, its middle, its way along the
    /// ground, how far the wind has carried its dust, and a ball around the machine.</summary>
    internal readonly record struct Lay(Vector3 Wind, Vector3 Middle, Vector2 Axis, Vector3 Drift, Vector4 Body);

    private void Aim(in Lay lay)
    {
        _lay = lay;
        var dust = (ShaderMaterial)Dust.MaterialOverride;
        dust.SetShaderParameter("drift", lay.Drift);
        dust.SetShaderParameter("body_ball", lay.Body);
        ((ShaderMaterial)Water.MaterialOverride).SetShaderParameter("body_ball", lay.Body);
        _slices[4].SetShaderParameter("body_ball", lay.Body);
        foreach (var slice in _slices) Lean(slice, lay);
        Lean(_shade, lay);
        Lean((ShaderMaterial)Lumps.MaterialOverride, lay);
        Lean((ShaderMaterial)Water.MaterialOverride, lay);

        static void Lean(ShaderMaterial? slice, in Lay lay)
        {
            slice?.SetShaderParameter("wind", lay.Wind);
            slice?.SetShaderParameter("middle", lay.Middle);
            slice?.SetShaderParameter("axis", lay.Axis);
        }
    }

    // The inside of soil that breaks is darker than its dust.
    private static Color Fresh(in Moment r) => r.Colour * r.Soil.Core;

    // Three values from 0 to 1 in one number, small ones finer than large ones. The shaders
    // undo it with unpack().
    private static float Bytes(float a, float b, float c)
    {
        static int Root(float x) => Byte((float)Sqrt(Clamp(x, 0, 1)));
        return Root(a) * 65536 + Root(b) * 256 + Root(c);
    }

    private static int Byte(float x) => (int)Round(Clamp(x, 0, 1) * 255);
}
