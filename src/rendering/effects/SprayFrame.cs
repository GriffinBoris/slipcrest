using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Rendering.Effects;

// Expose live grain samples to script probes without binding every bank
// in the replay ring to a separate Godot object.
public partial class SprayFrame : RefCounted
{
    internal readonly SprayBuffer Buffer = new();
    public int Count => Buffer.Count;
    public Vector3 Center(int index) => Buffer.Center(index);
    public void Clear() => Buffer.Clear();
    public void add(Vector3 point, Vector3 size, Color data) => Buffer.add(point, size, data);
    public void draw(MultiMesh mesh) => Buffer.draw(mesh);
    public void Project(GrainWorld grains, double clock, Vector3 air, SprayFrame grit,
        int capacity, int gritLimit, bool flooded, double skyOffset) =>
        Project(grains, clock, air, default, grit, capacity, gritLimit, flooded, skyOffset);
    internal void Project(GrainWorld grains, double clock, Vector3 air, StormFront front, SprayFrame grit,
        int capacity, int gritLimit, bool flooded, double skyOffset) =>
        Buffer.Project(grains, clock, air, front, grit.Buffer, capacity, gritLimit, flooded, skyOffset);
}

// Live lists are reused each draw. A replay slot owns a separate copy of
// the active samples, independent of later emission and GPU transforms.
internal sealed class SprayBuffer
{
    private readonly record struct Sample(Vector3 Center, Vector3 Size, Color Data, Vector3 Heading);
    private readonly List<Sample> _samples = new();
    public int Count => _samples.Count;
    public Vector3 Center(int index) => _samples[index].Center;

    // Alpha below one marks a wet lump. See clod.gdshader.
    internal static readonly Color Peat = new(0x4a2f1d59);

    internal static float Loam(Vector3 at) =>
        at.Z < Coast.Blend ? (float)Smooth(.08, .50, Coast.Sample(at.X, at.Z).X) : 0;

    // Clay from the wash, as clay_at in soil_tint.gdshaderinc.
    internal static readonly Color Clay = new(0x6a4c3266);
    internal static float Clayey(Vector3 at, double wet) => at.Z < Coast.Blend ? 0 : (float)Smooth(.55, .92, wet);

    public void Clear() => _samples.Clear();

    internal void CopyFrom(SprayBuffer source)
    {
        _samples.Clear();
        _samples.AddRange(source._samples);
    }

    public void add(Vector3 point, Vector3 size, Color data) => _samples.Add(new(point, size, data, default));
    internal void Add(Vector3 point, Vector3 size, Color data, Vector3 heading) => _samples.Add(new(point, size, data, heading));

    public void draw(MultiMesh mesh)
    {
        bool pigment = mesh.UseColors;
        for (int i = 0; i < Count; ++i)
        {
            var sample = _samples[i];
            var size = sample.Size;
            var v = sample.Heading;
            var basis = Basis.FromScale(size);
            if (!v.IsZeroApprox())
            {
                basis = Basis.LookingAt(v, Abs(v.Normalized().Y) > .96 ? Vector3.Right : Vector3.Up);
                basis.X *= size.X;
                basis.Y *= size.Y;
                basis.Z *= size.Z;
            }
            mesh.SetInstanceTransform(i, new(basis, sample.Center));
            if (pigment) mesh.SetInstanceColor(i, sample.Data);
            else mesh.SetInstanceCustomData(i, sample.Data);
        }
        mesh.VisibleInstanceCount = Count;
    }

    // Predict from the staggered 30 Hz integrator without advancing the
    // physical packets. Optical depth scales with volume per projected area.
    public void Project(GrainWorld grains, double clock, Vector3 air, StormFront front, SprayBuffer grit, int capacity, int gritLimit, bool flooded, double skyOffset)
    {
        const double pitch = SoilGrid.Pitch;
        for (int i = 0; i < grains.Count && Count < capacity; ++i)
        {
            ref readonly var load = ref grains.Loads[i];
            double volume = load.Amount * pitch * pitch;
            if (volume < .000002) continue;
            ref readonly var m = ref grains.Movement[i];
            double dt = Clamp(clock - m.Update, 0, .03334);
            var wind = air + StormFront.Downwind * (float)front.Gust(m.Position);
            var at = load.Predict(m, dt, wind, flooded, out var dv, out bool immersed, skyOffset);
            // Submerged grains continue to settle in the physical integrator.
            // The wake field shades the suspension. Transparent air plumes
            // would otherwise composite over the water on their way down.
            if (immersed) continue;
            var velocity = m.Velocity + dv;
            double age = m.Age + dt, dry = 1 - load.Moisture;
            double width = .118 + 1.16 * load.Spread.Length() * pitch;
            width += age * (.138 + .34 * dry + .16 * (load.Fineness >= 0 ? load.Fineness : .5));
            if (load.Bounced) width *= .61;
            double span = 1.22 * width + .037 * velocity.Length();
            double opacity = Min(1.48, 560 * volume / (span * width)) * (1 - .69 * dry * Smooth(.19, .67, age));
            if (opacity < .013) continue;
            double phase = load.Amount * 111.71 % 1;
            var seed = new Color((float)phase, (float)(-1 - load.Moisture), (float)(age * .5), (float)opacity);
            _samples.Add(new(at, new((float)span, (float)width, 1), seed, velocity));
            double life = .22 + .48 * load.Moisture;
            if (age >= life || volume <= .000024 || grit.Count >= gritLimit) continue;
            double scale = Clamp(Pow(volume, .3333) * 37, .9, 4.5) * (1 - Smooth(.42 * life, life, age));
            // Broken crust tumbles about its own axis as the packet spreads.
            var tumble = new Vector3((float)Cos(phase * Tau + age * 13), (float)Sin(phase * 39 + age * 9), (float)Sin(phase * Tau + age * 13));
            float loam = Loam(at), clay = Clayey(at, load.Moisture);
            var dims = Vector3.One * (float)(scale * (.72 + .9 * age + .3 * phase) * (1 + .75 * loam + .2 * clay));
            var tint = new Color(0xc39465ff).Lerp(new Color(0x613c21ff), (float)(.36 * phase + .6 * load.Moisture));
            tint = tint.Lerp(Clay.Darkened((float)(.4 * phase)), clay).Lerp(Peat.Darkened((float)(.45 * phase)), loam);
            grit._samples.Add(new(at, dims, tint, tumble));
        }
    }
}
