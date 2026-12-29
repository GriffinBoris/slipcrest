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
    // Clear air picks up sky radiance over long sightlines. Local dust
    // replaces it with the warm scattering of the suspended particles.
    private readonly record struct Haze(Color Tint, float Density, float Energy, float Scatter, float Aerial)
    {
        public Haze Mix(Haze other, float t) => new(Tint.Lerp(other.Tint, t),
            Mathf.Lerp(Density, other.Density, t), Mathf.Lerp(Energy, other.Energy, t),
            Mathf.Lerp(Scatter, other.Scatter, t), Mathf.Lerp(Aerial, other.Aerial, t));
    }

    private static readonly Haze Day = new(new Color("8bacd0"), .000274f, .557f, .095f, .29f);
    private static readonly Haze Amber = new(new Color("f5b08a"), .000603f, .48f, .227f, .24f);
    private static readonly Haze Night = new(new Color("778dc5"), .00058f, .104f, .026f, 0);
    private static readonly Haze Storm = new(new Color("efac6c"), .0137f, .664f, .16f, 0);

    // Eyes open up to moonlight, though it stays too dim for much colour.
    private void Vision(double night)
    {
        env.TonemapExposure = (float)Mathf.Lerp(1.10, 2.25, night);
        env.AdjustmentSaturation = (float)Mathf.Lerp(.938, .70, night);
    }

    private void Atmosphere(Haze air)
    {
        env.FogLightColor = air.Tint;
        env.FogDensity = air.Density;
        env.FogLightEnergy = air.Energy;
        env.FogSunScatter = air.Scatter;
        env.FogAerialPerspective = air.Aerial;
    }

    private static readonly Color[] Sun = [new("fff0df"), new("ffad72"), new("99bdff"), new("ffcb86")];
    private static readonly Color[] Fill = [new("90b8ef"), new("c3a7c3"), new("8daaff"), new("edb584")];
    private static readonly double[] Energy = [3.06, 2.06, .53, 1.22];
    private static readonly double[] Ambient = [.409, .39, .22, .57];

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
        Atmosphere(Day);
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
        key.LightColor = Sun[0].Lerp(Sun[1], (float)gold).Lerp(Sun[2], (float)night);
        key.LightEnergy = (float)(Mathf.Lerp(Energy[0], Energy[1], gold) * (1.0 - .975 * sink) * (1.0 - moon));
        key.LightEnergy += (float)(Energy[2] * moon);
        env.AmbientLightColor = Fill[0].Lerp(Fill[1], (float)gold).Lerp(Fill[2], (float)night);
        env.AmbientLightEnergy = (float)Mathf.Lerp(Mathf.Lerp(Ambient[0], Ambient[1], gold), Ambient[2], night);
        Atmosphere(Day.Mix(Amber, (float)gold).Mix(Night, (float)night));
        Vision(night);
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
            env.AmbientLightSkyContribution = index is 0 or 1 ? .68f : .335f;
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
            env.FogDensity = (float)(Storm.Density * (1.0 + .224 * pulse));
            key.LightEnergy = (float)(Energy[index] * (1.0 - .17 * pulse));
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
        env.FogAerialPerspective *= 1 - (float)veil;
        env.FogLightColor = env.FogLightColor.Lerp(new Color("e9aa70"), (float)veil);
        env.FogSunScatter = (float)Mathf.Lerp(env.FogSunScatter, .18, veil);
        env.AmbientLightColor = env.AmbientLightColor.Lerp(new Color("ffd6ae"), (float)veil);
        lamp_needed = lamp_needed || veil > .47;
    }

    public void _fixed(int index)
    {
        key.LookAt(-new Vector3(1.0f, (float)(index == 1 ? .162 : .608), 1.0f), Vector3.Up);
        bool day = index == 0;
        bool late = index == 1;
        key.LightColor = day ? new Color("ffdfbb") : late ? new Color("ffba81") : Sun[index];
        key.LightEnergy = day ? 3.28f : late ? 2.89f : (float)Energy[index];
        env.AmbientLightColor = day ? new Color("b0ccec") : late ? new Color("aabed8") : Fill[index];
        env.AmbientLightEnergy = day ? .356f : late ? .41f : (float)Ambient[index];
        Vision(index == 2 ? 1 : 0);
        Atmosphere(index switch { 0 => Day, 1 => Amber, 2 => Night, _ => Storm });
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
        key.LightColor = Sun[0].Lerp(Sun[1], (float)gold).Lerp(Sun[2], (float)night);
        key.LightEnergy = (float)(Mathf.Lerp(2.87, Energy[1], gold) * visible + .53 * moon);
        env.AmbientLightColor = Fill[0].Lerp(Fill[1], (float)gold).Lerp(Fill[2], (float)night);
        env.AmbientLightEnergy = (float)Mathf.Lerp(Mathf.Lerp(.435, .39, gold), .22, night);
        Atmosphere(Day.Mix(Amber, (float)gold).Mix(Night, (float)night));
        Vision(night);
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
