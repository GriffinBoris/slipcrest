using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Rendering.Effects;

public partial class WheelSpray
{
    // A handful of crumbs around one lump, solid and lit. It flies, hits the ground,
    // hops, rolls out and lies there for a moment.
    private struct Clod
    {
        internal Vector3 At, Velocity, Axis;
        internal float Turn, Size, Age, Wet, Sticky, Seed, Rest;
        internal Color Colour;
    }

    private const int ClodCount = 300;
    private const float Lying = 1.4f;
    private readonly Clod[] _crumbs = new Clod[ClodCount];
    private double _shed;
    private int _clods;
    private static ArrayMesh? _full, _lean;

    // Angular pieces of every size. The place of a piece in the handful is kept apart
    // from its shape, so the handful can open in flight while the pieces only turn.
    internal static ArrayMesh ClodMesh(bool lean)
    {
        ref var mesh = ref lean ? ref _lean : ref _full;
        if (mesh != null) return mesh;
        var rng = new RandomNumberGenerator { Seed = 6107 };
        var st = new SurfaceTool();
        st.Begin(Mesh.PrimitiveType.Triangles);
        st.SetSmoothGroup(uint.MaxValue);
        int pieces = lean ? 5 : 7;
        for (int i = 0; i < pieces; i++)
        {
            var at = i == 0 ? default : new Vector3(rng.Randfn(), rng.Randfn(), rng.Randfn()).LimitLength(2.2f);
            float size = i == 0 ? 1 : i < 4 ? rng.RandfRange(.38f, .62f) : rng.RandfRange(.13f, .34f);
            // A box with bent sides for the largest, and a chip with eight faces for the rest.
            bool large = i == 0;
            int n = large ? 14 : 6;
            var tip = new Vector3[n];
            for (int j = 0; j < 6; j++)
            {
                var axis = Vector3.Zero;
                axis[j / 2] = j % 2 == 0 ? 1 : -1;
                tip[j] = axis * rng.RandfRange(.62f, 1.25f) + new Vector3(rng.Randfn(), rng.Randfn(), rng.Randfn()) * .17f;
            }
            for (int j = 6; j < n; j++)
            {
                int k = j - 6;
                var corner = new Vector3((k & 1) * -2 + 1, (k >> 1 & 1) * -2 + 1, (k >> 2 & 1) * -2 + 1);
                tip[j] = corner * rng.RandfRange(.40f, .72f) + new Vector3(rng.Randfn(), rng.Randfn(), rng.Randfn()) * .10f;
            }
            void Face(int a, int b, int c)
            {
                bool flip = (tip[b] - tip[a]).Cross(tip[c] - tip[a]).Dot(tip[a] + tip[b] + tip[c]) > 0;
                foreach (int v in flip ? new[] { a, c, b } : new[] { a, b, c })
                {
                    st.SetUV(new(at.X, at.Y));
                    st.SetUV2(new(at.Z, i / (float)pieces));
                    st.AddVertex(tip[v] * size);
                }
            }
            for (int j = 0; j < 8; j++)
            {
                int a = j & 1, b = 2 + (j >> 1 & 1), c = 4 + (j >> 2 & 1);
                if (!large) Face(a, b, c);
                else
                {
                    Face(a, b, 6 + j);
                    Face(b, c, 6 + j);
                    Face(c, a, 6 + j);
                }
            }
        }
        st.GenerateNormals();
        mesh = st.Commit();
        return mesh;
    }

    // Clods leave through the same fan as the sheet, the heavy ones low.
    private void Shed(VehicleDynamics m, int i, double dt, in Moment r)
    {
        // The fuller the air, the fewer follow, so there are always some fresh ones at the tire.
        _shed += dt * Max(.3, _streamScale) * 130 * Min(5, r.Amount) * Max(0, r.Soil.Clods - .1) * (1 - _clods / (double)ClodCount);
        for (; _shed >= 1; _shed--)
        {
            float large = Mathf.Pow(_rng.Randf(), 5), side = _rng.RandfRange(-1, 1), lag = _rng.Randf();
            float high = Mathf.Lerp(Mathf.Pow(_rng.Randf(), 1.6f), .1f + .5f * _rng.Randf(), .35f + .5f * large);
            var kick = Leave(r, high, side) * _rng.RandfRange(.72f, 1.12f) + new Vector3(_rng.Randfn(), _rng.Randfn(), _rng.Randfn()) * .22f;
            AddClod(Source(m, i, side, lag), kick, (.0055f + .0150f * large) * (1 + .25f * r.Soil.Clods), (float)(dt * lag), r.Soil, Fresh(r), r.Wet);
        }
    }

    private void AddClod(Vector3 at, Vector3 velocity, float size, float age, in Spoil soil, Color colour, float wet)
    {
        if (_clods == ClodCount) return;
        _crumbs[_clods++] = new()
        {
            At = at + velocity * age, Velocity = velocity, Age = age, Size = size, Seed = _rng.Randf(), Turn = _rng.Randf() * Mathf.Tau,
            Axis = new Vector3(_rng.Randfn(), _rng.Randfn(), _rng.Randfn() + .01f).Normalized(), Colour = colour, Wet = wet, Sticky = soil.Sticky
        };
    }

    private void DrawClods(SandSimulation sand, double dt)
    {
        var air = sand.AirAt(_previous);
        float step = (float)dt;
        int count = 0;
        Clods.Clear();
        for (int i = 0; i < _clods; i++)
        {
            var c = _crumbs[i];
            c.Age += step;
            if (c.Rest > 0)
            {
                c.Rest += step;
                // The small ones are soon lost in the ground and make room for fresh ones.
                if (c.Rest > Lying * Mathf.Clamp(c.Size / .014f, .2f, 1)) continue;
            }
            else
            {
                if (c.Age > 5) continue;
                var against = c.Velocity - air * .1f;
                var dv = (Vector3.Down * (float)VehicleDynamics.Gravity - against * (.0011f / (c.Size + .004f) * against.Length())) * step;
                c.At += (c.Velocity + .5f * dv) * step;
                c.Velocity += dv;
                c.Turn += step * Mathf.Min(30, 1.6f * c.Velocity.Length() + 2);
                if (c.Velocity.Y < .6f)
                {
                    double floor = sand.Height(c.At.X, c.At.Z, c.At.Y + .3);
                    if (c.At.Y <= sand.WaterLevel(c.At.X, c.At.Z)) continue;
                    if (c.At.Y < floor + c.Size * .5f)
                    {
                        // It keeps half its pace along the ground and hops lower each time. Mud slaps down and stays.
                        var n = sand.Normal(c.At.X, c.At.Z, y: c.At.Y + .3);
                        float into = -c.Velocity.Dot(n), bounce = .30f * (1 - c.Wet) * (1 - c.Sticky);
                        c.Velocity = c.Velocity.Slide(n) * (.58f - .4f * c.Wet) + n * Mathf.Max(0, into) * bounce;
                        c.At.Y = (float)floor + c.Size * .5f;
                        if (c.Velocity.LengthSquared() < .12f) c.Rest = .001f;
                    }
                }
            }
            _crumbs[count++] = c;
            if (Clods.Full) continue;
            // A lying piece sinks into the loose ground.
            var at = c.At + Vector3.Down * (c.Size * 1.6f * Mathf.SmoothStep(.4f, Lying, c.Rest));
            var row = Clods.Add();
            SprayBatch.Place(row, new Basis(c.Axis, c.Turn) * Basis.FromScale(new Vector3(1 - .2f * c.Sticky, 1 - .35f * c.Sticky, 1 + .5f * c.Sticky) * c.Size), at);
            float flown = Mathf.Min(c.Age - c.Rest, 1.6f);
            SprayBatch.Paint(row, c.Colour with { A = c.Wet }, .012f + .13f * flown / (1 + .7f * flown), c.Seed, c.Sticky, c.Size);
        }
        _clods = count;
        Clods.Draw();
    }

#if DEBUG
    // Diagnostics for the tests, left out of player builds.
    public int LiveClods => _clods;
    public int LiveDust => Dust.Count;
    /// <summary>How much water a fall has thrown up lately, and how fast.</summary>
    public double CrownForce => _crown.Where(piece => _clock - piece.To.Born < .5).Sum(piece => (double)piece.To.Amount * piece.To.Kick.Y);
    public int ClodLimit => ClodCount;
    public int DustLimit => DustCount;
    public Vector3 Side(int i) => _cut[i].Kick;
    public double Thrust(int i) => 1 - Exp(-_cut[i].Torn / 9);
    public void Seed(long seed) => _rng.Seed = (ulong)seed;
    public Vector3 Root(int wheel) => Newest(wheel).At;
    public Vector3 Throw(int wheel) => _count[wheel] > 0 ? Newest(wheel).Kick : default;
    public int Strips(int wheel) => Min(_count[wheel], Reach);
    public double StripAge(int wheel, int back) => _clock - _moments[Slot(wheel, _count[wheel] - 1 - back)].Born;
    /// <summary>Where a grain in the middle of the sheet is now in still air, as roost.gdshaderinc draws it.</summary>
    public Vector3 Flown(int wheel, int back, float high)
    {
        ref readonly var r = ref _moments[Slot(wheel, _count[wheel] - 1 - back)];
        float age = (float)(_clock - r.Born), heavy = (float)Smooth(.002, .0065, r.Soil.Grain);
        float drag = Mathf.Lerp(.45f, Mathf.Lerp(.6f, .4f, heavy) + Mathf.Lerp(.30f, .17f, heavy) * r.Kick.Length(), high * high), reach = (1 - Mathf.Exp(-drag * age)) / drag;
        float tire = Mathf.Lerp(.32f, .46f, (float)Smooth(.14, .32, r.Width)), leaves = Mathf.Min(r.Tread + Mathf.Lerp(.6f, .95f, heavy) * high, Mathf.Max(1.5f, r.Tread));
        var tread = (new Vector3(r.Kick.X, 0, r.Kick.Z).Normalized() * (Mathf.Sin(leaves) - Mathf.Sin(r.Tread)) + Vector3.Up * (Mathf.Cos(r.Tread) - Mathf.Cos(leaves))) * tire;
        return r.At + tread + Leave(r, high, 0) * reach + Vector3.Down * (9.81f * (age - reach) / drag);
    }
    public double Amount(int wheel) => _contact[wheel].HasValue ? _amount[wheel] : 0;
#endif
}
