#nullable disable
using Godot;
using Slipcrest.Simulation.Terrain;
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
    // The fixed sun and moon stand over the sea to the north-east and rake
    // across the dunes.
    private static Vector3 Ray(double slope) => new(1, (float)slope, -1);
    public static readonly Vector3 MOON = Ray(.608);
    public double cycle_time = 0.0;
    public bool lamp_needed = false;
    // Storm light from the last frame is still on the sun and sky.
    private bool _dimmed;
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
    private static readonly Haze Dusty = new(new Color("efac6c"), .0137f, .664f, .16f, 0);

    // Eyes open up to moonlight, though it stays too dim for much colour.
    /// <summary>From 0 by day to 1 at night, for lamps that wake at dusk.</summary>
    internal float Dark { get; private set; }

    private void Vision(double night)
    {
        Dark = (float)night;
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
    // The front line, whether a storm is out, storms gone by and heat shimmer.
    public Vector4 front = Vector4.Zero;
    // Dust in the air around the local riders, from none to one.
    public double veil = 0.0;
    internal StormFront Storm { get; private set; }
    private MeshInstance3D _wall;
    private ShaderMaterial _dust;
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
            sky.SetShaderParameter("cumulus", GD.Load<Texture2D>("res://assets/sky/cumulus.png"));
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
        env.SsilSharpness = .68f;
        env.SsilNormalRejection = .72f;
        env.SsaoPower = 1.82f;
        env.GlowEnabled = true;
        env.GlowIntensity = .092f;
        env.GlowBloom = .003f;
        we.Environment = env;
        if (RenderingServer.GetRenderingDevice() != null)
            we.Compositor = new Compositor { CompositorEffects = [new PictureGuard()] };
        AddChild(we);
        AddChild(key);
        if (DisplayServer.GetName() != "headless") RaiseWall();
        key.LightColor = new Color("fff0df");
        key.LightEnergy = 3.06f;
        key.ShadowEnabled = true;
        // Distant dunes already have the sun horizon. Concentrate the four
        // shadow cascades near the tires to avoid streaks on grazing slopes.
        // Use filtered shadow maps with a bounded kernel. The contact-hardening
        // search was especially expensive when sand filled the garage view.
        key.LightAngularDistance = 0.0f;
        key.ShadowBias = .06f;
        // Open sand is nearly level with its own shadow. A smaller offset lets the
        // soft filter reach under it and prints a fine screen of dots.
        key.ShadowNormalBias = 2.4f;
        key.DirectionalShadowSplit2 = .148f;
        key.DirectionalShadowSplit3 = .394f;
        key.DirectionalShadowBlendSplits = true;
        key.ShadowBlur = .8f;
        key.LookAt(-MOON, Vector3.Up);
    }

    // One rectangle covers every view after the scene and its dust are drawn.
    private void RaiseWall()
    {
        _dust = new ShaderMaterial { Shader = GD.Load<Shader>("res://shaders/dust_storm.gdshader"), RenderPriority = 120 };
        _dust.SetShaderParameter("billow", GD.Load<Texture2D>("res://assets/sky/billow.png"));
        _wall = new MeshInstance3D
        {
            Name = "DustStorm",
            Mesh = new QuadMesh { Size = Vector2.One * 2 },
            MaterialOverride = _dust,
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
            CustomAabb = new Aabb(new(-65536, -2048, -65536), new(131072, 4096, 131072)),
            Visible = false
        };
        AddChild(_wall);
    }

    // The low dust at the foot of the wall follows the ground.
    public void SurveyGround(Sand sand)
    {
        if (_dust == null) return;
        const int Width = 192;
        const double Pitch = 32, Edge = Width * Pitch / 2;
        var heights = new float[Width * Width];
        for (int i = 0; i < heights.Length; i++)
            heights[i] = (float)Math.Max(0, sand.height((i % Width + .5) * Pitch - Edge, (i / Width + .5) * Pitch - Edge));
        var image = Image.CreateFromData(Width, Width, false, Image.Format.Rf, System.Runtime.InteropServices.MemoryMarshal.AsBytes<float>(heights).ToArray());
        _dust.SetShaderParameter("ground", ImageTexture.CreateFromImage(image));
    }

    // Draw it once behind the loading cover. The next frame hides it again.
    public void WarmStorm()
    {
        if (_wall != null) _wall.Visible = true;
    }

    // How much of the bounced light is in, and how far the shadow map reaches. Both take a few
    // seconds to change during a ride, so that nobody sees them come and go.
    private double _bounce = 1, _bounceGoal = 1, _reach = FarShadows, _reachGoal = FarShadows;
    private const double FarShadows = 94, NearShadows = 42;
    internal bool Bounced => env.SsaoEnabled;

    public void quality(bool high) => Quality(high, high, high, false);

    internal void Quality(bool bounced, bool farShadows, bool glow, bool slowly)
    {
        env.GlowEnabled = glow;
        _bounceGoal = bounced ? 1 : 0;
        _reachGoal = farShadows ? FarShadows : NearShadows;
        if (!slowly) (_bounce, _reach) = (_bounceGoal, _reachGoal);
        Light();
    }

    internal void Ease(double dt)
    {
        if (_bounce == _bounceGoal && _reach == _reachGoal) return;
        _bounce = Mathf.MoveToward(_bounce, _bounceGoal, dt / 1.5);
        _reach = Mathf.MoveToward(_reach, _reachGoal, 20 * dt);
        Light();
    }

    private void Light()
    {
        env.SsaoEnabled = env.SsilEnabled = _bounce > 0 || _bounceGoal > 0;
        env.SsaoIntensity = (float)(3.05 * _bounce);
        env.SsilIntensity = (float)(1.11 * _bounce);
        if (!env.SsaoEnabled) env.VolumetricFogEnabled = false;
        // Baked horizons take over beyond the cascades. The short map has two of them.
        bool two = _reach <= NearShadows;
        key.DirectionalShadowMode = two ? DirectionalLight3D.ShadowMode.Parallel2Splits : DirectionalLight3D.ShadowMode.Parallel4Splits;
        key.DirectionalShadowSplit1 = two ? .195f : .066f;
        key.DirectionalShadowMaxDistance = (float)_reach;
    }

    public void begin_dusk()
    {
        dusk_time = 0.0;
        sky_stamp = -1.0;
    }

    public void _dusk(double dt)
    {
        if (dt <= 0.0 && sky_stamp >= 0.0 && !_dimmed)
        {
            return;
        }
        if (sky_stamp == DUSK_LENGTH && !_dimmed)
        {
            return;
        }
        dusk_time = Math.Min(DUSK_LENGTH, dusk_time + dt);
        double gold = .34 + .66 * Mathf.SmoothStep(0.0, 64.0, dusk_time);
        double night = Mathf.SmoothStep(60.0, DUSK_LENGTH, dusk_time);
        double sink = Mathf.SmoothStep(58.0, 111.0, dusk_time);
        double slope = Mathf.Lerp(.608, .162, gold) - .23 * sink;
        // After the disc sinks, the cold night key grows into the moon's
        // direction. Both sun and moon shadows have a matching distant map.
        double moon = Mathf.SmoothStep(104.0, 156.0, dusk_time);
        sun_dir = Ray(slope).Normalized();
        key.LookAt(-Ray(Mathf.Lerp(Math.Max(.015, slope), .608, moon)), Vector3.Up);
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

    // A replay shows the sky and storm of its own moment, seen from its camera.
    private (double Time, Vector3 At)? _replay;
    public void replay(int index, GArray riders, double time, Vector3 at)
    {
        _replay = (time, at);
        conditions(index, 0, riders);
        _replay = null;
    }

    public void conditions(int index, double dt, GArray riders)
    {
        foreach (Variant mValue in riders)
        {
            Machine m = mValue.As<Machine>();
            if (m != null && m.sand != null)
            {
                m.sand.storm = index == 3;
                m.sand.fronts = index != 3;
            }
        }
        bool changed = index != climate;
        if (changed)
        {
            climate = index;
            env.AmbientLightSkyContribution = OpenSky;
            // Reading POSITION anywhere in a sky invalidates radiance as
            // each camera moves, so neither of them does.
            var target = index is 0 or 1 or 3 ? _panorama : _weather;
            if (sky_mat != target)
            {
                sky_mat = target;
                env.Sky.SkyMaterial = sky_mat;
                _lastSun = _lastMoon = Vector3.Zero;
            }
            sky_mat.SetShaderParameter("climate", index);
            sun_dir = Ray(index == 1 ? .162 : .608).Normalized();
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
        veil = 0;
        if (index == 4)
        {
            _dusk(terrain is RideSand ? terrain.soil.SeaClock - dusk_time : dt);
        }
        else if (index == CYCLE)
        {
            _cycle(terrain != null ? (_replay?.Time ?? terrain.clock) + terrain.sky_offset : cycle_time + dt);
        }
        else if (changed || _dimmed)
        {
            _fixed(index);
        }
        _dimmed = false;
        Storm = default;
        if (terrain != null && index != 3)
        {
            terrain.sample_air();
            Storm = terrain.soil.FrontAt(_replay?.Time ?? terrain.clock);
            Spread(riders);
        }
        if (index == 3)
        {
            storm_time = terrain is RideSand ? terrain.soil.SeaClock : storm_time + dt;
            double pulse = Math.Sin(.68 * storm_time + 1.7 * Math.Sin(.22 * storm_time));
            env.FogDensity = (float)(Dusty.Density * (1.0 + .224 * pulse));
            key.LightEnergy = (float)(Energy[index] * (1.0 - .17 * pulse));
        }
        // Use near-field light shafts only in suspended dust and night air.
        // Distant extinction remains governed by the horizon fog.
        double thickness = Math.Max(veil, index == 3 ? 1.0 : (lamp_needed ? .14 : 0.0));
        bool fog = env.SsaoEnabled && budget >= .82 && thickness > .01;
        if (env.VolumetricFogEnabled != fog)
        {
            env.VolumetricFogEnabled = fog;
        }
        if (fog)
        {
            env.VolumetricFogLength = 105.0f;
            env.VolumetricFogDensity = (float)(.0022 * thickness * _bounce);
            env.VolumetricFogAlbedo = new Color("bcd3ea").Lerp(new Color("ffca93"), (float)thickness);
            env.VolumetricFogAnisotropy = .43f;
        }
        _air(terrain);
    }

    private float OpenSky => climate is 0 or 1 ? .68f : .335f;

    // The wall is drawn at its place on the map. The one sun and sky that all
    // views share dim with the dust around the local riders.
    private void Spread(GArray riders)
    {
        StormFront storm = Storm;
        front = new Vector4((float)storm.Front, storm.Live ? (float)storm.Phase : 0, (float)storm.Birth, 0);
        if (!storm.Live) return;
        if (_replay is { } shot) veil = storm.Veil(shot.At);
        else foreach (Variant rider in riders) veil += storm.Veil(rider.As<Machine>().p) / riders.Count;
        Color light = key.LightColor * key.LightEnergy;
        Color fill = env.AmbientLightColor * env.AmbientLightEnergy;
        _dust?.SetShaderParameter("sunlight", new Vector3(light.R, light.G, light.B));
        _dust?.SetShaderParameter("skylight", new Vector3(fill.R, fill.G, fill.B));
        Color air = env.FogLightColor * env.FogLightEnergy;
        _dust?.SetShaderParameter("haze", new Vector4(air.R, air.G, air.B, env.FogDensity));
        env.AmbientLightSkyContribution = OpenSky * (1 - .7f * (float)veil);
        if (veil <= 0) return;
        _dimmed = true;
        key.LightEnergy *= (float)(1 - .9 * veil);
        key.LightColor = key.LightColor.Lerp(new Color("ffcf9c"), (float)veil);
        // Dust spreads the light evenly, so the shade fills in.
        env.AmbientLightEnergy *= 1 + 1.5f * (float)veil;
        env.AmbientLightColor = env.AmbientLightColor.Lerp(new Color("e0c6a6"), (float)veil);
    }

    /// <summary>Whether a rider at this point needs headlights.</summary>
    public bool lamps_at(Vector3 p) => lamp_needed || Storm.Veil(p) > .47;

    public void _fixed(int index)
    {
        key.LookAt(-Ray(index == 1 ? .162 : .608), Vector3.Up);
        bool day = index == 0;
        bool late = index == 1;
        key.LightColor = day ? new Color("ffdfbb") : late ? new Color("ffba81") : Sun[index];
        key.LightEnergy = day ? 3.28f : late ? 2.89f : (float)Energy[index];
        env.AmbientLightColor = day ? new Color("b0ccec") : late ? new Color("aabed8") : Fill[index];
        env.AmbientLightEnergy = day ? .356f : late ? .41f : (float)Ambient[index];
        Vision(index == 2 ? 1 : 0);
        Atmosphere(index switch { 0 => Day, 1 => Amber, 2 => Night, _ => Dusty });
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

    /// <summary>The one wind of all plants and cloth, by the clock of the ride. See
    /// shaders/breeze.gdshaderinc.</summary>
    public static void breeze(double clock, double speed)
    {
        Clock = clock;
        RenderingServer.GlobalShaderParameterSet("breeze", new Vector2((float)(clock % 720 * Math.Tau / 720), (float)speed));
    }

    /// <summary>The time of the ride that is on the screen, in a replay that of its frame.</summary>
    internal static double Clock { get; private set; }

    public void _air(Sand terrain)
    {
        Vector2 drift = Vector2.Zero;
        double threshold = .606;
        if (terrain != null)
        {
            Vector4 flow = terrain.wind_frame;
            // The upper wind stays steady while a storm passes below.
            double time = terrain.soil.SeaClock;
            double distance = time * 9.1 + (flow.X - time * (terrain.storm ? 13.8 : 4.1)) * .82;
            drift = new Vector2(StormFront.Downwind.X, StormFront.Downwind.Z) * (float)distance;
            drift += new Vector2(StormFront.Crosswind.X, StormFront.Crosswind.Z) * (float)(flow.Y * 4.1 + 28.0 * Math.Sin(time * .041));
            threshold += .038 * Math.Sin(time * .034);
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
        if (shimmer && env.SsaoEnabled && climate is 0 or CYCLE)
        {
            front.W = (float)(_bounce * Mathf.SmoothStep(.18, .73, sun_dir.Y));
        }
        _wall.Visible = front.Y > 0;
        RenderingServer.GlobalShaderParameterSet("dust_front", front);
        RenderingServer.GlobalShaderParameterSet("dust_path", new Vector4(Storm.Path.X, Storm.Path.Z, (float)Storm.Centre, Math.Max(1, (float)Storm.Width)));
        RenderingServer.GlobalShaderParameterSet("air_mass", cloud_state);
        RenderingServer.GlobalShaderParameterSet("key_ray", key.Basis.Z);
        if (terrain != null)
        {
            double clock = _replay?.Time ?? terrain.clock;
            breeze(clock, terrain.airflow(clock).Z);
            RenderingServer.GlobalShaderParameterSet("drift_lie", Drifts.Lie(clock + terrain.sky_offset, terrain.soil.WindSeed, terrain.fronts));
        }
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
