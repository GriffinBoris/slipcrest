#nullable disable
using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Weather;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

public partial class DesertSky
{
    // The showers of the moment that is on the screen, in a replay those of its frame.
    internal readonly Rain Rain = new();
    private static readonly StringName[] Cells = ["shower_a", "shower_b", "shower_c"];
    private ShaderMaterial _downpour;
    private MeshInstance3D _cloud;
    // How far the clouds over the riders shut out the sun and the sky, and what the mirrored sky knows of it.
    private float _gloom, _overcast, _mirrored;
    private Lightning _bolt;

    // Like the dust storm, one rectangle covers every view after the scene is drawn.
    private MeshInstance3D Screen(string name, ShaderMaterial material)
    {
        var screen = new MeshInstance3D
        {
            Name = name,
            Mesh = new QuadMesh { Size = Vector2.One * 2 },
            MaterialOverride = material,
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
            CustomAabb = new Aabb(new(-65536, -2048, -65536), new(131072, 4096, 131072)),
            Visible = false
        };
        AddChild(screen);
        return screen;
    }

    private void GatherRain(Sand terrain)
    {
        double now = terrain == null ? 0 : (_replay?.Time ?? terrain.clock) + terrain.sky_offset;
        if (Rain.Gather(now, terrain?.soil.WindSeed ?? 0, terrain is { fronts: true }, terrain is { monsoon: true }))
            for (int i = 0; i < Rain.Showers.Length; i++) RenderingServer.GlobalShaderParameterSet(Cells[i], Matrix(Rain.Showers[i]));
        _bolt = Rain.Struck;
    }

    // Lightning flickers once more and is over. Through miles of haze the eye still sees it well.
    private void Flash(Vector3 eye)
    {
        double age = Rain.Now - _bolt.Time, far = new Vector2(eye.X - (float)_bolt.X, eye.Z - (float)_bolt.Z).Length();
        double bright = age is < 0 or > 1 ? 0 : Math.Exp(-age / .07) + (age > .17 ? .8 * Math.Exp((.17 - age) / .15) : 0);
        _downpour?.SetShaderParameter("bolt", new Vector3((float)_bolt.X, (float)_bolt.Z, (float)(bright * Mathf.Lerp(1, .5, Dark) * (1 + Math.Min(3, far / 900)))));
        env.AmbientLightEnergy += .5f * _overcast * (float)(bright * Math.Exp(-far / 2200));
    }

    /// <summary>How far the rain over a point, or a cloud before the sun, shuts that out. As rain_cast in storm.gdshaderinc.</summary>
    private double Shut(Vector3 p)
    {
        Vector3 sun = key.Basis.Z;
        double flat = Math.Sqrt(sun.X * sun.X + sun.Z * sun.Z), off = Math.Min(2500, (1100 - p.Y) * flat / Math.Max(.05, sun.Y)) / Math.Max(1e-6, flat);
        return Math.Max(Rain.Cover(p.X, p.Z), Rain.Cover(p.X + sun.X * off, p.Z + sun.Z * off));
    }

    // The one sun and sky that all views share turn grey with the cloud over the local riders. The
    // ground under it that others see from afar is shaded in storm.gdshaderinc.
    private void Overcast(GArray riders)
    {
        _gloom = _overcast = 0;
        if (Rain.Showers.Length == 0) return;
        if (_downpour != null)
        {
            Color light = key.LightColor * key.LightEnergy * Mathf.Lerp(1.3f, .05f, Dark), fill = env.AmbientLightColor * env.AmbientLightEnergy * Mathf.Lerp(2.1f, .13f, Dark);
            Color air = env.FogLightColor * env.FogLightEnergy;
            _downpour.SetShaderParameter("sunlight", new Vector3(light.R, light.G, light.B));
            _downpour.SetShaderParameter("skylight", new Vector3(fill.R, fill.G, fill.B));
            _downpour.SetShaderParameter("haze", new Vector4(air.R, air.G, air.B, .6f * env.FogDensity));
        }
        if (_replay is { } shot) (_gloom, _overcast) = ((float)Shut(shot.At), (float)Rain.Cover(shot.At.X, shot.At.Z));
        else foreach (Variant rider in riders)
        {
            Vector3 p = rider.As<Machine>().p;
            _gloom += (float)Shut(p) / riders.Count;
            _overcast += (float)Rain.Cover(p.X, p.Z) / riders.Count;
        }
        Flash(_replay?.At ?? riders[0].As<Machine>().p);
        if (_gloom + _overcast <= 0) return;
        _dimmed = true;
        // As RAIN_SHUT in storm.gdshaderinc.
        key.LightEnergy *= 1 - .97f * _gloom;
        key.LightColor = key.LightColor.Lerp(new Color("cfd8e2"), _gloom);
        env.AmbientLightColor = env.AmbientLightColor.Lerp(new Color("a9b6c4"), .7f * _overcast * (1 - Dark));
        env.AmbientLightEnergy *= 1 + 1.25f * _overcast;
        env.TonemapExposure *= 1 + .35f * _overcast;
        env.AdjustmentSaturation = Mathf.Lerp(env.AdjustmentSaturation, 1, .6f * _overcast);
    }

    private void ShowRain()
    {
        var showers = Rain.Showers;
        float Age(int i) => i < Rain.Showers.Length ? (float)(Rain.Now - Rain.Showers[i].Start) : 0;
        _cloud.Visible = false;
        foreach (ref readonly var shower in showers) _cloud.Visible |= Math.Abs(Rain.Now - shower.Start - .5 * shower.Long) * StormFront.Speed < 5600;
        RenderingServer.GlobalShaderParameterSet("shower_ages", new Vector4(Age(0), Age(1), Age(2), showers.Length));
        RenderingServer.GlobalShaderParameterSet("shower_gloom", _gloom);
        // Each change of the sky filters its reflections again, so let it take small steps.
        if (Math.Abs(_overcast - _mirrored) < .03 && (_overcast == _mirrored || _overcast is > 0 and < 1)) return;
        _mirrored = _overcast;
        _panorama.SetShaderParameter("overcast", _mirrored);
        _weather.SetShaderParameter("overcast", _mirrored);
    }

    // The order of shaders/rain.gdshaderinc. Without a next storm all ground lies far off its track.
    private static Projection Matrix(in Shower s) => new(
        new((float)s.X, (float)s.Z, (float)(1 / StormFront.Speed), (float)s.Long),
        new((float)s.Centre, (float)(1 / s.Wide), (float)s.Peak, 0),
        new(s.Next.Path.X, s.Next.Path.Z, (float)s.Next.Birth, (float)s.Next.Phase),
        new((float)s.Next.Centre, s.Next.Pass > 0 ? (float)s.Next.Width : -1e6f, 0, 0));
}
