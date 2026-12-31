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
    private const double Step = 1 / 60.0, Longest = 2.2, Lug = 64 / 4095.0, Gap = .08, Follow = 8;
    // One strip in so many carries a curtain. Matches roost.gdshaderinc.
    private const int Curtain = 3;
    // A stream for the tread of each tire. In water every tire and the frame also throw one
    // to each side.
    private const int Reach = 136, Streams = 4 + 2 * VehicleDynamics.Stirrers, Capacity = 4 * Reach + 640;
    private readonly Moment[] _moments = new Moment[Streams * Reach];
    // Moments released by each stream, and the pulse of its lugs.
    private readonly int[] _count = new int[Streams];
    private readonly double[] _pulse = new double[Streams], _began = new double[Streams];
    // How fast the throw opens to the sides, and the angle behind the lowest point of the
    // tire at which the tread leaves the ground.
    private readonly double[] _open = new double[Streams], _tread = new double[4];
    private readonly bool[] _throws = new bool[Streams];
    private readonly (double From, double To, double Share)[] _burst = new (double, double, double)[Streams];
    private Vector3 _middle, _drift;
    private Vector4 _body;
    private Vector2 _axis = Vector2.Down;
    private Lay _lay;

    private readonly Stir[] _stirs = new Stir[VehicleDynamics.Stirrers];
    // The share of water in what a tire throws, and how water leaves it.
    private readonly float[] _drops = new float[4];
    private readonly Splash[] _splash = new Splash[VehicleDynamics.Stirrers];
    private readonly ShaderMaterial[] _slices = new ShaderMaterial[4];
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
        Scatter(mesh, lean ? 5 : 12);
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
        mesh.SurfaceSetMaterial(layer, _slices[layer] ??= Material("roost", layer));
    }

    // Handfuls of loose pieces around the strands, each the smallest triangle around a
    // circle. scatter.gdshader draws the pieces. UV.y stays zero, so they cast no shade.
    private void Scatter(ArrayMesh mesh, int handfuls)
    {
        var corners = new Vector3[3 * handfuls];
        var turns = new Vector2[corners.Length];
        var chances = new Vector2[corners.Length];
        for (int n = 0; n < corners.Length; n++)
        {
            corners[n] = new(2 * Mathf.Sin(n % 3 * Mathf.Tau / 3), 2 * Mathf.Cos(n % 3 * Mathf.Tau / 3), 0);
            turns[n] = new((n / 3 + .5f) / handfuls, 0);
            chances[n] = new((n / 3 + .5f) / handfuls, 0);
        }
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = corners;
        arrays[(int)Mesh.ArrayType.TexUV] = turns;
        arrays[(int)Mesh.ArrayType.TexUV2] = chances;
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        mesh.SurfaceSetMaterial(mesh.GetSurfaceCount() - 1, _slices[^1] ??= Material("scatter", _slices.Length - 1));
    }

    // Sample signed shear before the next wheel impulse. A coasting, locked
    // or unloaded tire cannot produce a powered fan.
    public double LoadedWheels(VehicleDynamics m, SandSimulation sand)
    {
        double pickup = 0, pace = new Vector2(m.Velocity.X, m.Velocity.Z).Length();
        bool driving = !m.ClutchPressed && Abs(m.Throttle) > .06;
        m.Stirs(sand, _stirs);
        for (int i = 0; i < _stirs.Length; i++) _splash[i] = Splash.From(_stirs[i]);
        var heart = m.Position + Vector3.Up * .3f;
        _body = new(heart.X, heart.Y, heart.Z, .8f + .75f * Abs((float)m.Wheels[0].anchor.X));
        _dive = Plunge(m);
        for (int i = 0; i < m.Wheels.Length; i++)
        {
            var tire = m.Wheels[i];
            _thrust[i] = _sideways[i] = _amount[i] = _tread[i] = 0;
            bool stands = tire.contact && tire.force >= 5, wet = _stirs[i].Draft > 0;
            _drops[i] = !wet ? 0 : stands ? (float)Smooth(.003, .13, _stirs[i].Depth) : 1;
            double jet = _splash[i].Jet;
            if (!stands)
            {
                // A tire that swims still throws water.
                _amount[i] = jet;
                if (wet) Settle(i, _stirs[i].At, 1);
                else _contact[i] = null;
                continue;
            }
            var at = tire.hit + Vector3.Up * (float)tire.sink;
            if (driving && !tire.front && !tire.roost.IsZeroApprox())
            {
                double load = Smooth(.04, 1, tire.force * m.Wheels.Length / (m.Mass * VehicleDynamics.Gravity));
                double slip = tire.shear * Sign(m.Throttle);
                double spin = Max(.74 * Smooth(.1, 3.95, slip), Smooth(1, 8, slip));
                if (tire.speed * m.Throttle <= 0) spin = 0;
                else
                {
                    double angle = Smooth(.4, 3.8, Abs(tire.lateral_slip));
                    _sideways[i] = Max(m.Powerslide, m.PowerOversteer) * angle * Sign(tire.lateral_slip) * load;
                }
                double pull = spin * load * (.35 + .65 * Abs(m.Throttle)) * (.67 + .33 * tire.loose);
                _thrust[i] = Max(pull, Abs(_sideways[i]));
                pickup = Max(pickup, _thrust[i]);
                // The tread leaves the ground behind the lowest point of the tire.
                _tread[i] = Acos(1 - Min(tire.sink, tire.radius) / tire.radius);
                at += tire.roost.Slide(Vector3.Up).Normalized() * (float)(tire.radius * Sin(_tread[i]));
                if (m.RutDepth > .16 && _thrust[i] > 0)
                {
                    double deep = Smooth(.16, .65, m.RutDepth);
                    at += tire.roost.Slide(Vector3.Up).Normalized() * (float)(tire.radius * .34 * deep);
                    at.Y += (float)(deep * tire.radius * 1.16);
                    at.Y = (float)Max(at.Y, sand.Height(at.X, at.Z, m.Position.Y) + .033);
                }
            }
            // A rolling tire ploughs a little aside, a landing or a skid a lot.
            double plough = Min(1, tire.plow) * (.26 * Smooth(3, 17, pace) + .4 * Smooth(1.2, 6, Abs(tire.lateral_slip)));
            _amount[i] = double.Lerp(Max(_thrust[i], Max(plough, .9 * tire.strike)), jet, _drops[i]);
            if (wet) at.Y = Max(at.Y, _stirs[i].At.Y);
            Settle(i, at, tire.moisture);
        }
        return pickup;
    }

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

    /// <summary>The middle of the throw of one tire, and how fast it opens to the sides.</summary>
    public Vector3 Impulse(VehicleDynamics m, int i, out double spread)
    {
        var tire = m.Wheels[i];
        var kick = tire.roost;
        var basis = m.Orientation;
        double speed = m.Velocity.Dot(basis.Z), flow = Smooth(.1, 13, Abs(speed));
        double fan = Min(1, tire.plow) * (.5 + .5 * flow) + tire.strike * 3;
        spread = 1.6 + 1.1 * fan;
        if (_thrust[i] > 0)
        {
            // A sliding tire pushes a wall of soil ahead of it and throws it high.
            kick += basis.X.Slide(Vector3.Up).Normalized() * (float)(_sideways[i] * Min(7, 1.8 + Abs(tire.lateral_slip) * .85));
            kick.Y += (float)(2.1 * Abs(_sideways[i]));
            return kick;
        }
        spread = 1.1 + 1.7 * fan;
        kick = m.Velocity.Slide(Vector3.Up) * .16f + basis.X * (float)Clamp(tire.lateral_slip * .32, -2.5, 2.5);
        kick.Y = (float)(.7 + 1.5 * fan);
        return kick;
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
            var kick = Impulse(m, i, out double spread);
            if (_drops[i] > 0)
            {
                kick = kick.Lerp(_splash[i].Tail(_stirs[i].Motion), _drops[i]);
                spread = double.Lerp(spread, .8 + .12 * _splash[i].Rise, _drops[i]);
            }
            // Longer in the air it also comes down farther back.
            float size = _soil[i].Size;
            // A full plume opens wider too, so an eye right behind the machine sees both its flanks.
            spread *= .75 + .25 * size;
            // The hardest slides would shoot it over the trees, so both speeds level off.
            kick = Level(kick.Slide(Vector3.Up), 12) + Vector3.Up * Level(new(0, kick.Y * Mathf.Sqrt(size), 0), 10).Y;
            aim = new(Steady(m, i, _contact[i]!.Value, dt), kick, 0, 5 + .55 * Abs(tire.shear) + .5 * m.Velocity.Length(), (float)(amount * size), (float)spread,
                Heading(m.Orientation.Z), (float)tire.width, _soil[i] with { Air = Beaten(kick) }, _colour[i], (float)tire.moisture, (float)_tread[i]);
        }
        if (!Stream(i, aim, _origin[i], dt)) return;
        // The plume points from the tire to where its soil falls behind.
        Point(new(_kick[i].X - m.Velocity.X, _kick[i].Z - m.Velocity.Z), aim.At, dt);
        Shed(m, i, dt, Newest(i));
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
    // pulse, and origin where it was a tick ago. False when nothing leaves.
    private bool Stream(int i, in Moment aim, Vector3 origin, double dt)
    {
        if (aim.Amount < Least)
        {
            // A tire that hops goes on throwing. One that lets go ends its sheet thinly.
            if (!_throws[i] || _clock - Newest(i).Born < Gap) return false;
            for (int k = 0; k < Math.Min(8, _count[i]); k++)
            {
                ref var last = ref _moments[Slot(i, _count[i] - 1 - k)];
                last = last with { Amount = last.Amount * k / 8 };
            }
            return _throws[i] = false;
        }
        if (!_throws[i]) (_began[i], _kick[i], _open[i]) = (_clock, aim.Kick, aim.Spread);
        _throws[i] = true;
        double follow = 1 - Exp(-dt * Follow);
        _kick[i] = _kick[i].Lerp(aim.Kick, (float)follow);
        _open[i] = double.Lerp(_open[i], aim.Spread, follow);
        _pulse[i] += dt * aim.Pulse;
        // No two lugs find the same grip, so the plume is uneven. It swells when it starts.
        double grip = 1 + .11 * Sin(_pulse[i] * .53 + i) + .09 * Sin(_pulse[i] * 1.31 + 2 * i) + .06 * Sin(_pulse[i] * 2.7);
        // Water breaks off in bursts, and no two last equally long.
        ref var burst = ref _burst[i];
        burst.Share += dt * (5 + 14 * burst.To);
        if (burst.Share >= 1) burst = (burst.To, _rng.Randf(), 0);
        double wild = (double.Lerp(burst.From, burst.To, burst.Share * burst.Share * (3 - 2 * burst.Share)) - .5) * aim.Soil.Water;
        var now = aim with
        {
            Kick = _kick[i] * (float)(grip * (1 + .55 * wild)), Born = _clock, Pulse = Round(_pulse[i] / Lug) * Lug,
            Amount = aim.Amount * (float)(Smooth(-.03, .24, _clock - _began[i]) * (1 + 1.3 * wild)), Spread = (float)_open[i]
        };
        // The newest moment stays with the tire until its strip is long enough. Water flies
        // in larger pieces than soil and gets by with half as many.
        bool follows = _count[i] > 1 && _clock - _moments[Slot(i, _count[i] - 2)].Born < Step * (1 + aim.Soil.Water);
        if (follows) Newest(i) = now;
        else
        {
            if (_count[i] == 0 || _began[i] == _clock || _clock - Newest(i).Born > .1)
                Keep(i, now with { At = origin, Born = _clock - Min(dt, .05), Pulse = now.Pulse - 3 * Lug, Amount = 0 });
            Keep(i, now);
        }
        return true;
    }

    private static Vector3 Level(Vector3 speed, float most) => speed / Mathf.Sqrt(1 + speed.LengthSquared() / (most * most));
    private static int Slot(int stream, int n) => stream * Reach + n % Reach;
    private ref Moment Newest(int i) => ref _moments[Slot(i, _count[i] - 1)];
    private void Keep(int i, in Moment moment) => _moments[Slot(i, _count[i]++)] = moment;

    /// <summary>The start of a grain in a sheet: how high it leaves, from 0 to 1, and
    /// how far to the side, from -1 to 1. Matches roost.gdshaderinc.</summary>
    private static Vector3 Leave(in Moment r, float high, float side)
    {
        var v = new Vector3(r.Kick.X, 0, r.Kick.Z) * Mathf.Lerp(1.4f, .05f, Mathf.Pow(high, 1.7f));
        v += new Vector3(Mathf.Cos(r.Heading), 0, -Mathf.Sin(r.Heading)) * (side * r.Spread * Mathf.Lerp(.55f, 1, high));
        v.Y = r.Kick.Y * Mathf.Lerp(.05f, 1.42f, high);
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
        (row[4], row[5], row[6], row[7]) = (b.At.X, b.At.Y, b.At.Z, SprayBatch.Pair(step / .1, (b.Pulse - a.Pulse) / 4));
        (row[8], row[9], row[10], row[11]) = (a.Kick.X, a.Kick.Y, a.Kick.Z, SprayBatch.Pair(a.Pulse / 64 % 1, a.Heading / Tau));
        SprayBatch.Paint(row, new(b.Kick.X, b.Kick.Y, b.Kick.Z, SprayBatch.Pair(a.Amount / 4, b.Amount / 4)),
            SprayBatch.Pair(b.Spread / 8, b.Tread / PI), SprayBatch.Four(b.Soil.Grain / .02f, b.Soil.Sticky, b.Soil.Flat, b.Soil.Hard), Shade(Fresh(b)),
            SprayBatch.Pair(.5 * Max(b.Wet, water) + .5 * water, b.Width) * (curtain ? -1 : 1));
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
        copy[15] = SprayBatch.Pair(share * a.Amount / 4, share * b.Amount / 4);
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

    // Three bytes in one number, dark tones finer than bright ones.
    private static float Shade(Color c)
    {
        static double Byte(float x) => Round(Sqrt(Clamp(x, 0, 1)) * 255);
        return (float)(Byte(c.R) * 65536 + Byte(c.G) * 256 + Byte(c.B));
    }
}
