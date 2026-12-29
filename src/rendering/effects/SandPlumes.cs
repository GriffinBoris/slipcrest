#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using Slipcrest.Rendering.Effects;
using Slipcrest.Simulation.Terrain;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class SandPlumes : Node3D
{
    // 120 Hz, two seconds per flight, two riders with four wheels each.
    public const int MAX_PARCELS = 2 * 120 * 2 * 4;
    public const int CAP = 72;
    public const int GRAINS = 192;
    public const double RANGE_SQ = 34.0 * 34.0;
    public SprayFrame core_frame = new SprayFrame();
    public SprayFrame dust_frame = new SprayFrame();
    public SprayFrame grit_frame = new SprayFrame();
    public MultiMesh core = new MultiMesh();
    public MultiMesh dust = new MultiMesh();
    public MultiMesh grit = new MultiMesh();
    private readonly SandPulse[] _pulses = new SandPulse[CAP];
    public int PulseCount { get; private set; }
    public GDict observed = new GDict();
    public int revision = -1;
    public double stamp = -1.0;

    public void _batch(MultiMesh batch, Mesh mesh, int count, bool plume)
    {
        MultiMeshInstance3D item = new MultiMeshInstance3D();
        item.Layers = 1;
        item.CastShadow = GeometryInstance3D.ShadowCastingSetting.Off;
        item.CustomAabb = new Aabb(Vector3.One * -50000.0f, Vector3.One * 100000.0f);
        batch.TransformFormat = MultiMesh.TransformFormatEnum.Transform3D;
        batch.UseCustomData = plume;
        batch.UseColors = !plume;
        batch.Mesh = mesh;
        batch.InstanceCount = count;
        batch.VisibleInstanceCount = 0;
        item.Multimesh = batch;
        AddChild(item);
    }

    // A handful of angular crumbs that travel together. Each is a skewed
    // octahedron, so its facets catch the light as the group turns over.
    private static ArrayMesh Clods()
    {
        RandomNumberGenerator rng = new RandomNumberGenerator();
        rng.Seed = 6107;
        SurfaceTool st = new SurfaceTool();
        st.Begin(Mesh.PrimitiveType.Triangles);
        st.SetSmoothGroup(uint.MaxValue);
        for (int i = 0; i < 9; i++)
        {
            Vector3 at = new Vector3(rng.Randfn(), rng.Randfn(), rng.Randfn()) * (i == 0 ? .0f : .0145f);
            float size = .0033f * Mathf.Pow(rng.RandfRange(.42f, 1.0f), 1.5f) * (i == 0 ? 1.15f : 1.0f);
            Vector3[] tip = new Vector3[6];
            for (int j = 0; j < 6; j++)
            {
                Vector3 axis = Vector3.Zero;
                axis[j / 2] = j % 2 == 0 ? 1.0f : -1.0f;
                tip[j] = at + (axis * rng.RandfRange(.55f, 1.35f) + new Vector3(rng.Randfn(), rng.Randfn(), rng.Randfn()) * .19f) * size;
            }
            for (int j = 0; j < 8; j++)
            {
                Vector3 a = tip[j & 1], b = tip[2 + (j >> 1 & 1)], c = tip[4 + (j >> 2 & 1)];
                bool flip = (b - a).Cross(c - a).Dot(a + b + c - 3.0f * at) > 0.0;
                foreach (Vector3 v in flip ? new Vector3[] { a, c, b } : new Vector3[] { a, b, c }) st.AddVertex(v);
            }
        }
        st.GenerateNormals();
        return st.Commit();
    }

    public override void _Ready()
    {
        QuadMesh cloud = new QuadMesh();
        ShaderMaterial puff = new ShaderMaterial();
        puff.Shader = GD.Load<Shader>("res://shaders/plume.gdshader");
        cloud.Material = puff;
        _batch(dust, cloud, CAP, true);
        _batch(core, cloud, MAX_PARCELS, true);
        AddChild(WheelSpray.ShadowCloud(core));
        ArrayMesh clump = Clods();
        StandardMaterial3D pigment = new StandardMaterial3D();
        pigment.VertexColorUseAsAlbedo = true;
        pigment.VertexColorIsSrgb = true;
        pigment.Roughness = .91f;
        pigment.MetallicSpecular = .12f;
        clump.SurfaceSetMaterial(0, pigment);
        _batch(grit, clump, GRAINS, false);
    }

    public void clear()
    {
        PulseCount = 0;
        observed.Clear();
        stamp = -1.0;
        core_frame.Clear();
        dust_frame.Clear();
        grit_frame.Clear();
        if (IsNodeReady())
        {
            core.VisibleInstanceCount = 0;
            dust.VisibleInstanceCount = 0;
            grit.VisibleInstanceCount = 0;
        }
    }

    public void _release(Sand sand, GArray riders)
    {
        foreach (Variant old in new GArray(observed.Keys))
        {
            if (!sand.slides.Contains(old.As<Slough>()))
            {
                observed.Remove(old);
            }
        }
        foreach (Variant fanValue in sand.slides)
        {
            Slough fan = fanValue.As<Slough>();
            if (fan.transport < .026 || fan.last - observed.GetValueOrDefault(fan, -1.0).AsDouble() < .068)
            {
                continue;
            }
            observed[fan] = fan.last;
            double dist = RANGE_SQ;
            foreach (Variant riderValue in riders)
            {
                Machine rider = riderValue.As<Machine>();
                Vector2 pos = new Vector2(rider.p.X, rider.p.Z);
                dist = Math.Min(dist, pos.DistanceSquaredTo(fan.position));
            }
            if (dist >= RANGE_SQ)
            {
                continue;
            }
            // Keep this independent of the random stream used by tire physics.
            // Follow the same curved front as the transfer solver. A widening
            // slide spreads the available grit over both trailing margins.
            int spans = (int)Math.Ceiling((double)(fan.width / .56));
            Vector2 lateral = new Vector2(-fan.direction.Y, fan.direction.X);
            for (int i = 0; i < spans; i++)
            {
                double t = (i + .5) * 2.0 / spans - 1.0;
                double trail = Math.Min(.24, fan.width * .21) * t * t;
                Vector2 q = fan.position + lateral * (float)(.5 * fan.width * t) - fan.direction * (float)trail;
                SandPulse pulse = new SandPulse();
                pulse.birth = fan.last;
                pulse.damp = sand.strata(q.X, q.Y).Y;
                pulse.origin = new Vector3(q.X, (float)(sand.height(q.X, q.Y) + .071), q.Y);
                Vector3 n = sand.support(q.X, q.Y);
                Vector3 tangent = new Vector3(fan.direction.X, 0.0f, fan.direction.Y).Slide(n).Normalized();
                pulse.forward = tangent * (float)fan.speed;
                pulse.across = tangent.Cross(n) * (float)(fan.width / spans);
                pulse.gust = sand.air.Slide(n) * .115f;
                pulse.energy = Math.Sqrt(fan.transport) * (1.0 - Mathf.SmoothStep(100.0, RANGE_SQ, dist));
                pulse.energy *= 1.0 - .42 * Math.Abs(t);
                pulse.turn = ((long)GD.Hash(new Vector3(q.X, (float)fan.age, q.Y)) & 65535) / 65535.0;
                if (PulseCount == CAP)
                {
                    Array.Copy(_pulses, 1, _pulses, 0, --PulseCount);
                }
                _pulses[PulseCount++] = pulse;
            }
        }
    }

    // The inner stream follows the actual conserved mass shared by both
    // riders, including any partial deposit or ricochet. Predict from the last
    // staggered 30 Hz update using the same integrator as SandSimulation.Fly. Never
    // advance the real parcel or add a second hand-authored deposit.
    public void _parcels(Sand sand)
    {
        grit_frame.Clear();
        core_frame.Clear();
        core_frame.Project(sand.in_flight, sand.clock, sand.air, grit_frame, MAX_PARCELS, GRAINS / 2, sand.field.Flooded, sand.sky_offset);
        core_frame.draw(core);
    }

    public void sync(Sand sand, GArray riders, double dt)
    {
        if (revision != sand.revision)
        {
            clear();
            revision = sand.revision;
        }
        if (dt <= 0.0 || sand.clock <= stamp)
        {
            return;
        }
        stamp = sand.clock;
        _parcels(sand);
        if (!(sand.slides.Count == 0) || !(observed.Count == 0))
        {
            _release(sand, riders);
        }
        if (PulseCount == 0)
        {
            grit_frame.draw(grit);
            return;
        }
        int count = 0;
        dust_frame.Clear();
        for (int index = 0; index < PulseCount; index++)
        {
            var pulse = _pulses[index];
            double age = stamp - pulse.birth;
            if (age >= .52)
            {
                continue;
            }
            _pulses[count] = pulse;
            double f = age / .52;
            Vector3 point = pulse.origin + (float)age * (pulse.forward * .64f + pulse.gust);
            point.Y += (float)(.091 * f);
            double size = (.448 + .664 * Math.Sqrt(f)) * (.58 + .54 * pulse.energy);
            Vector3 volume = new Vector3((float)(size * 1.26), (float)(size * .71), 1.0f);
            // Cohesive clods shed much less fine dust than a dry crest.
            double opacity = .36 * pulse.energy * (1.0 - f) * (1.0 - f) * (1.0 - .87 * pulse.damp);
            dust_frame.add(point, volume, new Color((float)pulse.turn, (float)(1.0 - pulse.turn), (float)f, (float)opacity));
            count += 1;
            if (age > .25)
            {
                continue;
            }
            for (int i = 0; i < 5; i++)
            {
                if (grit_frame.Count >= GRAINS)
                {
                    break;
                }
                double a = pulse.turn * Math.Tau + i * 2.399963;
                Vector3 v = pulse.forward * (float)(1.0 + .37 * Math.Cos(a)) + pulse.across * .67f * (float)Math.Sin(a);
                v.Y += (float)((.54 + .51 * Math.Cos(a * 1.7)) * (1.0 - .43 * pulse.damp));
                Vector3 p = pulse.origin + (pulse.across * .37f * (float)Math.Sin(a)) + v * (float)age;
                p.Y -= (float)(4.905 * age * age);
                if (age > .073 && p.Y < sand.height(p.X, p.Z))
                {
                    continue;
                }
                double r = pulse.energy * (1.30 + .78 * Math.Cos(a * 2.0)) * (1.0 - Mathf.SmoothStep(.14, .25, age));
                r *= 1.0 + .51 * pulse.damp;
                Vector3 size_v = new Vector3(1.0f, (float)(.75 + .34 * Math.Sin(a)), 1.18f) * (float)r;
                Color sand_tint = new Color(0x834122ff).Lerp(new Color(0xeeb875ff), (float)(.5 + .5 * Math.Sin(a)));
                grit_frame.add(p, size_v, sand_tint.Lerp(new Color(0x774022ff), (float)(.64 * pulse.damp)));
            }
        }
        PulseCount = count;
        dust_frame.draw(dust);
        grit_frame.draw(grit);
    }
}
