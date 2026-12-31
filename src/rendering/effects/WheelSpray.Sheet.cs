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
    private const double Step = 1 / 60.0, Longest = 2.2, Lug = 64 / 4095.0, Gap = .08;
    // One strip in so many carries a curtain. Matches roost.gdshaderinc.
    private const int Curtain = 3;
    private const int Reach = 136;
    private readonly Moment[] _moments = new Moment[4 * Reach];
    // Moments released by each wheel, and the pulse of its lugs.
    private readonly int[] _count = new int[4];
    private readonly double[] _pulse = new double[4], _began = new double[4];
    // How fast the throw opens to the sides, and the angle behind the lowest point of the
    // tire at which the tread leaves the ground.
    private readonly double[] _open = new double[4], _tread = new double[4];
    private readonly bool[] _throws = new bool[4];
    private Vector3 _middle, _drift;
    private Vector4 _body;
    private Vector2 _axis = Vector2.Down;
    private Lay _lay;

    private readonly Stir[] _stirs = new Stir[VehicleDynamics.Stirrers];
    // The share of water in what a tire throws, and how water leaves it.
    private readonly float[] _drops = new float[4];
    private readonly Splash[] _splash = new Splash[4];
    private readonly ShaderMaterial[] _slices = new ShaderMaterial[3];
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

    // Sample signed shear before the next wheel impulse. A coasting, locked
    // or unloaded tire cannot produce a powered fan.
    public double LoadedWheels(VehicleDynamics m, SandSimulation sand)
    {
        double pickup = 0, pace = new Vector2(m.Velocity.X, m.Velocity.Z).Length();
        bool driving = !m.ClutchPressed && Abs(m.Throttle) > .06;
        m.Stirs(sand, _stirs);
        var heart = m.Position + Vector3.Up * .3f;
        _body = new(heart.X, heart.Y, heart.Z, .8f + .75f * Abs((float)m.Wheels[0].anchor.X));
        for (int i = 0; i < m.Wheels.Length; i++)
        {
            var tire = m.Wheels[i];
            _thrust[i] = _sideways[i] = _amount[i] = _tread[i] = 0;
            bool stands = tire.contact && tire.force >= 5, wet = _stirs[i].Draft > 0;
            _drops[i] = !wet ? 0 : stands ? (float)Smooth(.003, .13, _stirs[i].Depth) : 1;
            var splash = _splash[i] = Splash.From(_stirs[i]);
            if (!stands)
            {
                // A tire that swims still throws water.
                _amount[i] = splash.Jet;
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
            _amount[i] = double.Lerp(Max(_thrust[i], Max(plough, .9 * tire.strike)), splash.Jet, _drops[i]);
            if (wet) at.Y = Max(at.Y, _stirs[i].At.Y);
            Settle(i, at, tire.moisture);
        }
        return pickup;
    }

    private void Settle(int i, Vector3 at, double moisture)
    {
        Place(i, at);
        _soil[i] = Spoil.At(at, moisture, out _colour[i]).In(_drops[i], ref _colour[i]);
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
        bool stands = i < m.Wheels.Length && _contact[i].HasValue;
        double amount = stands ? _amount[i] : 0;
        if (amount < .012)
        {
            // A tire that hops goes on throwing. One that lets go ends its sheet thinly.
            if (!_throws[i] || _clock - Newest(i).Born < Gap) return;
            for (int k = 0; k < Math.Min(8, _count[i]); k++)
            {
                ref var last = ref _moments[Slot(i, _count[i] - 1 - k)];
                last = last with { Amount = last.Amount * k / 8 };
            }
            _kick[i] = default;
            _throws[i] = false;
            return;
        }
        if (!_throws[i]) _began[i] = _clock;
        _throws[i] = true;
        var tire = m.Wheels[i];
        var aim = Impulse(m, i, out double spread);
        if (_drops[i] > 0)
        {
            aim = aim.Lerp(_splash[i].Tail(_stirs[i].Motion), _drops[i]);
            spread = double.Lerp(spread, .8 + .12 * _splash[i].Rise, _drops[i]);
        }
        // Longer in the air it also comes down farther back.
        float size = _soil[i].Size;
        // The hardest slides would shoot it over the trees, so both speeds level off.
        aim = Level(aim.Slide(Vector3.Up), 12) + Vector3.Up * Level(new(0, aim.Y * Mathf.Sqrt(size), 0), 10).Y;
        _kick[i] = _kick[i].IsZeroApprox() ? aim : _kick[i].Lerp(aim, (float)(1 - Exp(-dt * 15)));
        _open[i] = _clock == _began[i] ? spread : double.Lerp(_open[i], spread, 1 - Exp(-dt * 15));
        _pulse[i] += dt * (5 + .55 * Abs(tire.shear) + .5 * m.Velocity.Length());
        var nose = m.Orientation.Z;
        // No two lugs find the same grip, so the plume is uneven. It swells when it starts.
        double grip = 1 + .11 * Sin(_pulse[i] * .53 + i) + .09 * Sin(_pulse[i] * 1.31 + 2 * i) + .06 * Sin(_pulse[i] * 2.7);
        amount *= Smooth(-.03, .24, _clock - _began[i]);
        var now = new Moment(_contact[i]!.Value, _kick[i] * (float)grip, _clock, Round(_pulse[i] / Lug) * Lug, (float)(amount * size), (float)_open[i],
            Mathf.PosMod(Mathf.Atan2(nose.X, nose.Z), Mathf.Tau), (float)tire.width, _soil[i], _colour[i], (float)tire.moisture, (float)_tread[i]);
        // The newest moment stays with the tire until its strip is long enough.
        bool follows = _count[i] > 1 && _clock - _moments[Slot(i, _count[i] - 2)].Born < Step;
        if (follows) _moments[Slot(i, _count[i] - 1)] = now;
        else
        {
            if (_count[i] == 0 || _began[i] == _clock || _clock - Newest(i).Born > .1)
                Keep(i, now with { At = _origin[i], Born = _clock - Min(dt, .05), Pulse = now.Pulse - 3 * Lug, Amount = 0 });
            Keep(i, now);
        }
        // The plume points from the tire to where its soil falls behind.
        var way = new Vector2(_kick[i].X - m.Velocity.X, _kick[i].Z - m.Velocity.Z);
        if (way.LengthSquared() > .25f) _axis = _axis.Lerp(way.Normalized(), (float)(1 - Exp(-dt * 12))).Normalized();
        _middle = now.At + new Vector3(_axis.X, .5f, _axis.Y) * 1.2f;
        Shed(m, i, dt, now);
    }

    private static Vector3 Level(Vector3 speed, float most) => speed / Mathf.Sqrt(1 + speed.LengthSquared() / (most * most));
    private static int Slot(int wheel, int n) => wheel * Reach + n % Reach;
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
        for (int i = 0; i < 4; i++)
        {
            // The newest first: a camera that follows sees it behind all the others.
            for (int n = _count[i] - 1; n >= Max(1, _count[i] - Reach + 2); n--)
            {
                ref readonly var a = ref _moments[Slot(i, n - 1)];
                ref readonly var b = ref _moments[Slot(i, n)];
                double age = _clock - a.Born, step = b.Born - a.Born;
                if (age > Longest || a.Amount + b.Amount <= 0 || step > .1 || a.At.DistanceSquaredTo(b.At) > 25) continue;
                if (age > .35 + .34 * Max(a.Kick.Y, b.Kick.Y) || Sheets.Full) continue;
                var row = Sheets.Add();
                (row[0], row[1], row[2], row[3]) = (a.At.X, a.At.Y, a.At.Z, (float)age);
                (row[4], row[5], row[6], row[7]) = (b.At.X, b.At.Y, b.At.Z, SprayBatch.Pair(step / .1, (b.Pulse - a.Pulse) / 4));
                (row[8], row[9], row[10], row[11]) = (a.Kick.X, a.Kick.Y, a.Kick.Z, SprayBatch.Pair(a.Pulse / 64 % 1, a.Heading / Tau));
                SprayBatch.Paint(row, new(b.Kick.X, b.Kick.Y, b.Kick.Z, SprayBatch.Pair(a.Amount / 4, b.Amount / 4)),
                    SprayBatch.Pair(b.Spread / 8, b.Tread / PI), SprayBatch.Pair(b.Soil.Grain / .02, b.Soil.Sticky), Shade(Fresh(b)),
                    SprayBatch.Pair(.5 * Max(b.Wet, b.Soil.Water) + .5 * b.Soil.Water, b.Width) * (n % Curtain == 0 ? -1 : 1));
                // Fine sand has no pieces.
                if (b.Soil.Grain > .0021f) row.CopyTo(Lumps.Add());
            }
        }
        Sheets.Draw();
        Lumps.Draw();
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
        foreach (var slice in _slices.Append(_shade).Append((ShaderMaterial)Lumps.MaterialOverride))
        {
            slice?.SetShaderParameter("wind", lay.Wind);
            slice?.SetShaderParameter("middle", lay.Middle);
            slice?.SetShaderParameter("axis", lay.Axis);
        }
    }

    // The inside of soil that breaks is darker than its dust.
    private static Color Fresh(in Moment r) => r.Colour * Mathf.Lerp(1, .66f, r.Soil.Clods);

    // Three bytes in one number, dark tones finer than bright ones.
    private static float Shade(Color c)
    {
        static double Byte(float x) => Round(Sqrt(Clamp(x, 0, 1)) * 255);
        return (float)(Byte(c.R) * 65536 + Byte(c.G) * 256 + Byte(c.B));
    }
}
