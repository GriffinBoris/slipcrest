#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using Slipcrest.Rendering.Effects;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

/// <summary>Dust and crumbs off sand that slides down a bank.</summary>
public partial class SandPlumes : Node3D
{
    public const int CAP = 72;
    public const int GRAINS = 96;
    public const double RANGE_SQ = 34.0 * 34.0;
    public SprayBatch dust = SprayBatch.Clouds(CAP);
    public SprayBatch grit = new SprayBatch(GRAINS, WheelSpray.ClodMesh(true), WheelSpray.Material("clod", 0));
    private readonly SandPulse[] _pulses = new SandPulse[CAP];
    public int PulseCount { get; private set; }
    public GDict observed = new GDict();
    public int revision = -1;
    public double stamp = -1.0;

    public override void _Ready()
    {
        AddChild(dust);
        AddChild(grit);
    }

    public void clear()
    {
        PulseCount = 0;
        observed.Clear();
        stamp = -1.0;
        dust.Clear();
        grit.Clear();
        dust.Draw();
        grit.Draw();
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
                Spoil.At(pulse.origin, pulse.damp, out pulse.colour);
                Vector3 n = sand.support(q.X, q.Y);
                Vector3 tangent = new Vector3(fan.direction.X, 0.0f, fan.direction.Y).Slide(n).Normalized();
                pulse.forward = tangent * (float)fan.speed;
                pulse.across = tangent.Cross(n) * (float)(fan.width / spans);
                pulse.gust = sand.air_at(pulse.origin).Slide(n) * .115f;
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
        dust.Clear();
        grit.Clear();
        if (!(sand.slides.Count == 0) || !(observed.Count == 0))
        {
            _release(sand, riders);
        }
        int count = 0;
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
            // Cohesive clods shed much less fine dust than a dry crest.
            double opacity = .5 * pulse.energy * (1.0 - f) * (1.0 - f) * (1.0 - .87 * pulse.damp);
            SprayBatch.Puff(dust.Add(), point, size * 1.26, size * .8, pulse.colour, pulse.turn, 1.0 - pulse.turn, f, opacity);
            count += 1;
            if (age > .25)
            {
                continue;
            }
            for (int i = 0; i < 2; i++)
            {
                if (grit.Full)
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
                r *= .0045 * (1.0 + .51 * pulse.damp);
                var row = grit.Add();
                SprayBatch.Place(row, new Basis(Vector3.Up, (float)a).Scaled(Vector3.One * (float)r), p);
                SprayBatch.Paint(row, pulse.colour with { A = (float)pulse.damp }, .03f + .3f * (float)age, (float)pulse.turn, 0, (float)r);
            }
        }
        PulseCount = count;
        dust.Draw();
        grit.Draw();
    }
}
