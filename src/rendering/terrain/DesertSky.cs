#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Environment = Godot.Environment;

namespace Slipcrest.Runtime;

public partial class DesertSky : Node3D
{
    public DirectionalLight3D key = new DirectionalLight3D();
    public Environment env = new Environment();
    private readonly ShaderMaterial _panorama = new(), _weather = new();
    private ShaderMaterial sky_mat;
    private Vector3 _lastSun, _lastMoon;
    public const int CYCLE = 5;
    public const double CYCLE_LENGTH = 720.0;
    public static readonly Vector3 MOON = new Vector3(1.0f, .608f, 1.0f);
    public double cycle_time = 0.0;
    public bool lamp_needed = false;
    private float _horizonBlend;
    public Vector4 cloud_state = Vector4.Zero;
    public Vector3 sun_dir = MOON.Normalized();
    public Vector3 moon_dir = MOON.Normalized();
    public static ImageTexture weather_map = default;
    // Fixed presets use baked horizons. The day cycle traces its own sun path.
    public static readonly GArray SUN = new GArray { "fff0df", "ffad72", "99bdff", "ffcb86" };
    public static readonly GArray ENERGY = new GArray { 3.06, 2.06, .40, 1.22 };
    public static readonly GArray FILL = new GArray { "90b8ef", "c3a7c3", "8daaff", "edb584" };
    public static readonly GArray AMBIENT = new GArray { .409, .39, .122, .57 };
    public static readonly GArray HAZE = new GArray { "c7c4ca", "f29074", "778dc5", "efac6c" };
    public static readonly GArray DENSITY = new GArray { .00055, .00072, .00058, .0137 };
    public static readonly GArray HAZE_ENERGY = new GArray { .545, .542, .104, .664 };
    public static readonly GArray SCATTER = new GArray { .081, .245, .026, .16 };
    public int climate = -1;
    public double storm_time = 0.0;
    public Vector4 front = Vector4.Zero;
    public bool shimmer = true;
    public double budget = 1.0;
    public const double DUSK_LENGTH = 180.0;
    public double dusk_time = 0.0;
    public double sky_stamp = -1.0;
    public GArray receivers = new GArray();

    public static void _clouds()
    {
        if (weather_map != null)
        {
            return;
        }
        // Generate the optical density field once. Clouds and their shadows
        // sample several differently oriented scales of the same field.
        FastNoiseLite field = new FastNoiseLite();
        field.NoiseType = FastNoiseLite.NoiseTypeEnum.SimplexSmooth;
        field.Seed = 2971;
        field.Frequency = .017f;
        field.FractalType = FastNoiseLite.FractalTypeEnum.Fbm;
        field.FractalOctaves = 6;
        field.FractalGain = .52f;
        Image cells = field.GetSeamlessImage(512, 512, false, false, .19f);
        cells.GenerateMipmaps();
        weather_map = ImageTexture.CreateFromImage(cells);
        RenderingServer.GlobalShaderParameterSet("cloud_cells", weather_map);
    }

    public override void _Ready()
    {
        if (DisplayServer.GetName() != "headless")
        {
            _clouds();
        }
        WorldEnvironment we = new WorldEnvironment();
        env.BackgroundMode = Environment.BGMode.Sky;
        env.Sky = new Sky();
        _panorama.Shader = GD.Load<Shader>("res://shaders/panorama.gdshader");
        _panorama.SetShaderParameter("afternoon", GD.Load<Texture2D>("res://assets/study/afternoon.hdr"));
        _weather.Shader = GD.Load<Shader>("res://shaders/sky.gdshader");
        foreach (var sky in new[] { _panorama, _weather })
        {
            sky.SetShaderParameter("clouds", GD.Load<Texture2D>("res://assets/sky/dusk.hdr"));
            sky.SetShaderParameter("daylight", GD.Load<Texture2D>("res://assets/sky/daylight.hdr"));
            sky.SetShaderParameter("ranges", GD.Load<Texture2D>("res://assets/sky/ranges.png"));
        }
        sky_mat = _panorama;
        env.Sky.SkyMaterial = sky_mat;
        env.Sky.RadianceSize = Sky.RadianceSizeEnum.Size512;
        env.Sky.ProcessMode = Sky.ProcessModeEnum.Incremental;
        env.AmbientLightSource = Environment.AmbientSource.Sky;
        env.AmbientLightColor = new Color("90b8ef");
        env.AmbientLightSkyContribution = .335f;
        env.AmbientLightEnergy = .409f;
        env.ReflectedLightSource = Environment.ReflectionSource.Sky;
        env.TonemapMode = Environment.ToneMapper.Agx;
        // Leave room for sand glare and polished metal without clipping gear.
        env.TonemapExposure = 1.10f;
        env.TonemapAgxContrast = 1.48f;
        env.AdjustmentEnabled = true;
        env.AdjustmentSaturation = .938f;
        env.FogEnabled = true;
        env.FogDensity = .00055f;
        env.FogLightColor = new Color("c7c4ca");
        env.FogLightEnergy = .545f;
        env.FogSunScatter = .081f;
        env.FogSkyAffect = .0f;
        env.SsaoEnabled = true;
        env.SsaoRadius = .51f;
        env.SsilRadius = 2.14f;
        env.SsilIntensity = 1.11f;
        env.SsilSharpness = .68f;
        env.SsilNormalRejection = .72f;
        env.SsaoPower = 1.82f;
        env.SsaoIntensity = 3.05f;
        env.GlowEnabled = true;
        env.GlowIntensity = .092f;
        env.GlowBloom = .003f;
        we.Environment = env;
        AddChild(we);
        AddChild(key);
        if (DisplayServer.GetName() != "headless")
        {
            AddChild(new DesertCamp());
        }
        key.LightColor = new Color("fff0df");
        key.LightEnergy = 3.06f;
        key.ShadowEnabled = true;
        // Distant dunes already have the sun horizon. Concentrate the four
        // shadow cascades near the tires to avoid streaks on grazing slopes.
        // Use filtered shadow maps with a bounded kernel. The contact-hardening
        // search was especially expensive when sand filled the garage view.
        key.LightAngularDistance = 0.0f;
        key.ShadowBias = .041f;
        key.ShadowNormalBias = .84f;
        key.DirectionalShadowMaxDistance = 90.0f;
        key.DirectionalShadowSplit1 = .066f;
        key.DirectionalShadowSplit2 = .148f;
        key.DirectionalShadowSplit3 = .394f;
        key.DirectionalShadowBlendSplits = true;
        key.ShadowBlur = 1.36f;
        key.LookAt(-new Vector3(1.0f, .608f, 1.0f), Vector3.Up);
    }

    public void quality(bool high) => quality(high, true);
    public void quality(bool high, bool full_detail) => quality(high, full_detail, false);
    public void quality(bool high, bool full_detail, bool economy) => quality(high, full_detail, economy, false);
    public void quality(bool high, bool full_detail, bool economy, bool district)
    {
        env.SsaoEnabled = high && full_detail;
        env.SsilEnabled = high && full_detail;
        env.GlowEnabled = high && !economy;
        if (!full_detail)
        {
            env.VolumetricFogEnabled = false;
        }
        // Baked dune horizons take over beyond the two local shadow cascades.
        bool short_range = economy || district;
        key.DirectionalShadowMode = short_range ? DirectionalLight3D.ShadowMode.Parallel2Splits : DirectionalLight3D.ShadowMode.Parallel4Splits;
        key.DirectionalShadowSplit1 = (float)(short_range ? .195 : .066);
        if (short_range)
        {
            key.DirectionalShadowMaxDistance = (float)(economy ? 42.0 : 51.0);
        }
        else
        {
            key.DirectionalShadowMaxDistance = (float)(high && full_detail ? 94.0 : 74.0);
        }
    }

    public void begin_dusk()
    {
        dusk_time = 0.0;
        sky_stamp = -1.0;
    }

    public void _dusk(double dt)
    {
        if (dt <= 0.0 && sky_stamp >= 0.0)
        {
            return;
        }
        if (sky_stamp == DUSK_LENGTH)
        {
            return;
        }
        dusk_time = Math.Min(DUSK_LENGTH, dusk_time + dt);
        double gold = .34 + .66 * Mathf.SmoothStep(0.0, 64.0, dusk_time);
        double night = Mathf.SmoothStep(60.0, DUSK_LENGTH, dusk_time);
        _horizonBlend = (float)(gold * (1 - night));
        double sink = Mathf.SmoothStep(58.0, 111.0, dusk_time);
        double slope = Mathf.Lerp(.608, .162, gold) - .23 * sink;
        // After the disc sinks, the cold night key grows into the moon's
        // direction. Both sun and moon shadows have a matching distant map.
        double moon = Mathf.SmoothStep(104.0, 156.0, dusk_time);
        sun_dir = new Vector3(1.0f, (float)slope, 1.0f).Normalized();
        key.LookAt(-new Vector3(1.0f, (float)Mathf.Lerp(Math.Max(.015, slope), .608, moon), 1.0f), Vector3.Up);
        key.LightColor = new Color(SUN[0].AsString()).Lerp(new Color(SUN[1].AsString()), (float)gold).Lerp(new Color(SUN[2].AsString()), (float)night);
        key.LightEnergy = (float)(Mathf.Lerp(ENERGY[0].AsDouble(), ENERGY[1].AsDouble(), gold) * (1.0 - .975 * sink) * (1.0 - moon));
        key.LightEnergy += (float)(ENERGY[2].AsDouble() * moon);
        env.AmbientLightColor = new Color(FILL[0].AsString()).Lerp(new Color(FILL[1].AsString()), (float)gold).Lerp(new Color(FILL[2].AsString()), (float)night);
        env.AmbientLightEnergy = (float)Mathf.Lerp(Mathf.Lerp(AMBIENT[0].AsDouble(), AMBIENT[1].AsDouble(), gold), AMBIENT[2].AsDouble(), night);
        env.FogLightColor = new Color(HAZE[0].AsString()).Lerp(new Color(HAZE[1].AsString()), (float)gold).Lerp(new Color(HAZE[2].AsString()), (float)night);
        env.FogDensity = (float)Mathf.Lerp(Mathf.Lerp(DENSITY[0].AsDouble(), DENSITY[1].AsDouble(), gold), DENSITY[2].AsDouble(), night);
        env.FogLightEnergy = (float)Mathf.Lerp(Mathf.Lerp(HAZE_ENERGY[0].AsDouble(), HAZE_ENERGY[1].AsDouble(), gold), HAZE_ENERGY[2].AsDouble(), night);
        env.FogSunScatter = (float)Mathf.Lerp(Mathf.Lerp(SCATTER[0].AsDouble(), SCATTER[1].AsDouble(), gold), SCATTER[2].AsDouble(), night);
        foreach (Variant receiverValue in receivers)
        {
            var receiver = receiverValue.AsGodotObject();
            if (receiver is GroundMesh field) field.sunlight(gold, night);
            else if (receiver is DesertCamp camp) camp.sunlight(gold, night);
        }
        // Integrate the light and fog each rendered frame. Filter the sky's
        // reflection map incrementally at most four times per second.
        if (sky_stamp < 0.0 || dusk_time - sky_stamp >= .25 || dusk_time == DUSK_LENGTH)
        {
            sky_stamp = dusk_time;
            sky_mat.SetShaderParameter("evening", new Vector3((float)gold, (float)night, (float)slope));
        }
    }

    public void conditions(int index, double dt, GArray riders)
    {
        foreach (Variant mValue in riders)
        {
            Machine m = mValue.As<Machine>();
            if (m != null && m.sand != null)
            {
                m.sand.storm = index == 3;
                m.sand.fronts = index == CYCLE;
            }
        }
        bool changed = index != climate;
        if (changed)
        {
            climate = index;
            _horizonBlend = index == 1 ? 1 : 0;
            // Reading POSITION anywhere in a sky invalidates radiance as
            // each camera moves. Only the drifting deck needs parallax.
            var target = index is 0 or 1 or 3 ? _panorama : _weather;
            if (sky_mat != target)
            {
                sky_mat = target;
                env.Sky.SkyMaterial = sky_mat;
                _lastSun = _lastMoon = Vector3.Zero;
            }
            sky_mat.SetShaderParameter("climate", index);
            sun_dir = new Vector3(1.0f, (float)(index == 1 ? .162 : .608), 1.0f).Normalized();
            moon_dir = MOON.Normalized();
            lamp_needed = index > 0;
            receivers.Clear();
            foreach (Node item in GetChildren())
            {
                if (item.HasMethod("atmosphere"))
                {
                    if (item is GroundMesh field) field.atmosphere(index);
                    else if (item is DesertCamp camp) camp.atmosphere(index);
                }
                if (item.HasMethod("sunlight"))
                {
                    receivers.Add(item);
                }
            }
            if (index == 4)
            {
                begin_dusk();
            }
        }
        Sand terrain = !(riders.Count == 0) ? riders[0].As<Machine>().sand : null;
        front = Vector4.Zero;
        if (index == 4)
        {
            _dusk(dt);
        }
        else if (index == CYCLE)
        {
            _cycle(terrain != null ? terrain.clock + terrain.sky_offset : cycle_time + dt);
            if (terrain != null)
            {
                _front(terrain.front_age(terrain.clock));
            }
        }
        else if (changed)
        {
            _fixed(index);
        }
        if (index == 3)
        {
            storm_time += dt;
            double pulse = Math.Sin(.68 * storm_time + 1.7 * Math.Sin(.22 * storm_time));
            env.FogDensity = (float)(DENSITY[index].AsDouble() * (1.0 + .224 * pulse));
            key.LightEnergy = (float)(ENERGY[index].AsDouble() * (1.0 - .17 * pulse));
        }
        // Use near-field light shafts only in suspended dust and night air.
        // Distant extinction remains governed by the horizon fog.
        double thickness = Math.Max(front.Y, index == 3 ? 1.0 : (lamp_needed ? .14 : 0.0));
        bool fog = env.SsaoEnabled && budget >= .82 && thickness > .01;
        if (env.VolumetricFogEnabled != fog)
        {
            env.VolumetricFogEnabled = fog;
        }
        if (fog)
        {
            env.VolumetricFogLength = 105.0f;
            env.VolumetricFogDensity = (float)(.0022 * thickness);
            env.VolumetricFogAlbedo = new Color("bcd3ea").Lerp(new Color("ffca93"), (float)thickness);
            env.VolumetricFogAnisotropy = .43f;
        }
        _air(terrain);
    }

    // X is signed front distance, Y local optical thickness, Z wall
    // visibility, W heat shimmer. The dry lee gradually clears after passage.
    public void _front(double age)
    {
        double veil = Mathf.SmoothStep(-5.0, 12.0, age) * (1.0 - Mathf.SmoothStep(43.0, 76.0, age));
        double wall = Mathf.SmoothStep(-49.0, -24.0, age) * (1.0 - Mathf.SmoothStep(42.0, 74.0, age));
        front = new Vector4((float)(-age * 23.0), (float)veil, (float)wall, 0.0f);
        if (wall <= 0.0)
        {
            return;
        }
        double gust = .88 + .12 * Math.Sin(age * .73 + 1.41 * Math.Sin(age * .32));
        key.LightEnergy *= (float)(1.0 - .67 * veil);
        key.LightColor = key.LightColor.Lerp(new Color("ffbb79"), (float)veil);
        env.FogDensity = (float)Mathf.Lerp(env.FogDensity, .0104 * gust, veil);
        env.FogLightColor = env.FogLightColor.Lerp(new Color("e9aa70"), (float)veil);
        env.FogSunScatter = (float)Mathf.Lerp(env.FogSunScatter, .18, veil);
        env.AmbientLightColor = env.AmbientLightColor.Lerp(new Color("ffd6ae"), (float)veil);
        lamp_needed = lamp_needed || veil > .47;
    }

    public void _fixed(int index)
    {
        key.LookAt(-new Vector3(1.0f, (float)(index == 1 ? .162 : .608), 1.0f), Vector3.Up);
        key.LightColor = new Color(SUN[index].AsString());
        key.LightEnergy = (float)ENERGY[index].AsDouble();
        env.AmbientLightColor = new Color(FILL[index].AsString());
        env.AmbientLightEnergy = (float)AMBIENT[index].AsDouble();
        env.FogLightColor = new Color(HAZE[index].AsString());
        env.FogDensity = (float)DENSITY[index].AsDouble();
        env.FogLightEnergy = (float)HAZE_ENERGY[index].AsDouble();
        env.FogSunScatter = (float)SCATTER[index].AsDouble();
        if (new GArray { 0, 1 }.Contains(index))
        {
            bool late = index == 1;
            key.LightColor = new Color(late ? "ffba81" : "ffdfbb");
            key.LightEnergy = (float)(late ? 2.89 : 3.28);
            env.AmbientLightColor = new Color(late ? "aabed8" : "b0ccec");
            env.AmbientLightSkyContribution = .68f;
            env.AmbientLightEnergy = (float)(late ? .41 : .356);
            env.FogDensity = (float)(late ? .00221 : .00102);
            env.FogLightColor = new Color(late ? "ffca92" : "e0e3eb");
            env.FogLightEnergy = (float)(late ? .54 : .685);
            env.FogSunScatter = (float)(late ? .19 : .118);
        }
        else
        {
            env.AmbientLightSkyContribution = .335f;
        }
    }

    // Eight minutes of daylight and four of night. The accelerated clock is
    // attached to the desert, so weather pauses with play and survives a save.
    public void _cycle(double seconds)
    {
        cycle_time = Mathf.PosMod(seconds, CYCLE_LENGTH);
        double local = Mathf.PosMod(cycle_time / CYCLE_LENGTH + .103, 1.0);
        double orbit = Math.PI * (local < 2.0 / 3.0 ? local * 1.5 : 1.0 + 3.0 * (local - 2.0 / 3.0));
        double east = -Math.Cos(orbit) * .70710678;
        double sweep = Math.Sin(orbit) * .31464265;
        sun_dir = new Vector3((float)(east + sweep), (float)(Math.Sin(orbit) * .89555), (float)(east - sweep)).Normalized();
        moon_dir = -sun_dir;
        float altitude = sun_dir.Y;
        double gold = 1.0 - Mathf.SmoothStep(.025, .395, altitude);
        double night = 1.0 - Mathf.SmoothStep(-.25, -.016, altitude);
        double visible = Mathf.SmoothStep(-.015, .115, altitude);
        double moon = 1.0 - Mathf.SmoothStep(-.30, -.076, altitude);
        // Switch hemispheres only with the direct light extinguished.
        Vector3 ray = altitude >= -.022 ? sun_dir : moon_dir;
        key.LookAt(-ray, Vector3.Up);
        key.LightColor = new Color(SUN[0].AsString()).Lerp(new Color(SUN[1].AsString()), (float)gold).Lerp(new Color(SUN[2].AsString()), (float)night);
        key.LightEnergy = (float)(Mathf.Lerp(2.87, ENERGY[1].AsDouble(), gold) * visible + .455 * moon);
        env.AmbientLightColor = new Color(FILL[0].AsString()).Lerp(new Color(FILL[1].AsString()), (float)gold).Lerp(new Color(FILL[2].AsString()), (float)night);
        env.AmbientLightEnergy = (float)Mathf.Lerp(Mathf.Lerp(.435, .39, gold), .147, night);
        env.FogLightColor = new Color(HAZE[0].AsString()).Lerp(new Color(HAZE[1].AsString()), (float)gold).Lerp(new Color(HAZE[2].AsString()), (float)night);
        env.FogDensity = (float)Mathf.Lerp(Mathf.Lerp(.00051, .00073, gold), .00067, night);
        env.FogLightEnergy = (float)Mathf.Lerp(Mathf.Lerp(.58, .48, gold), .125, night);
        env.FogSunScatter = (float)Mathf.Lerp(Mathf.Lerp(.085, .23, gold), .031, night);
        lamp_needed = altitude < .19;
        foreach (Variant receiverValue in receivers)
        {
            var receiver = receiverValue.AsGodotObject();
            if (receiver is GroundMesh field) field.sunlight(gold, night);
            else if (receiver is DesertCamp camp) camp.sunlight(gold, night);
        }
        sky_mat.SetShaderParameter("evening", new Vector3((float)gold, (float)night, altitude));
    }

    public void _air(Sand terrain)
    {
        Vector2 drift = Vector2.Zero;
        double threshold = .606;
        if (terrain != null)
        {
            Vector4 flow = terrain.wind_frame;
            // Integrated travel remains continuous through a gust. Use a steady
            // upper wind through a storm transition, unlike saltating grit.
            double distance = terrain.clock * 9.1 + (flow.X - terrain.clock * (terrain.storm ? 13.8 : 4.1)) * .82;
            drift = new Vector2(-.357f, .934f) * (float)distance + terrain.phase * 9.7f;
            drift += new Vector2(.934f, .357f) * (float)(flow.Y * 4.1 + 28.0 * Math.Sin(terrain.clock * .041));
            threshold += .038 * Math.Sin(terrain.clock * .034 + .37 * terrain.phase.X);
        }
        double depth = (climate < 2 ? .14 : .69) * Mathf.SmoothStep(.05, .36, key.Basis.Z.Y);
        if (climate == 3)
        {
            depth = 0.0;
        }
        cloud_state = new Vector4(drift.X, drift.Y, (float)threshold, (float)depth);
        if (DisplayServer.GetName() == "headless")
        {
            return;
        }
        if (shimmer && env.SsaoEnabled && new GArray { 0, CYCLE }.Contains(climate))
        {
            front.W = (float)(Mathf.SmoothStep(.18, .73, sun_dir.Y) * (1.0 - front.Y));
        }
        RenderingServer.GlobalShaderParameterSet("dust_front", front);
        RenderingServer.GlobalShaderParameterSet("air_mass", cloud_state);
        RenderingServer.GlobalShaderParameterSet("key_ray", key.Basis.Z);
        // The moving sun uses real cascades instead of fixed horizons.
        var ridge = new Vector2(_horizonBlend, climate == CYCLE ? 0 : climate == 3 ? .44f : 1);
        RenderingServer.GlobalShaderParameterSet("ridge_sun", ridge);
        // Global wind and cloud shadows still follow every simulation
        // step. A material write also schedules a cubemap update.
        if (_lastSun != sun_dir)
        {
            sky_mat.SetShaderParameter("solar", sun_dir);
            _lastSun = sun_dir;
        }
        if (sky_mat == _weather && _lastMoon != moon_dir)
        {
            sky_mat.SetShaderParameter("lunar", moon_dir);
            _lastMoon = moon_dir;
        }
    }
}
