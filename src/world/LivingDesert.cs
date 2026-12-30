#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using GDict = Godot.Collections.Dictionary;
using Slipcrest.Delivery;
using Slipcrest.Rendering.Effects;

namespace Slipcrest.Runtime;

public partial class LivingDesert : Node3D
{
    public const int WHIRLS = 4;
    public const int PUFFS = 56;
    private static readonly string[] Balloons = ["balloon0", "balloon1", "balloon2"];
    public DesertMap chart = new DesertMap();
    public int placed = -1;
    public GDict groups = new GDict();
    public GDict meshes = new GDict();
    // Refill these groups when a camera enters a new scenery cell. Keep the
    // previous capacity so a boundary crossing doesn't allocate per prop.
    private readonly Dictionary<string, (MultiMesh Mesh, List<Transform3D> Poses)> _scenery = [];
    public MultiMesh airborne = new MultiMesh();
    internal readonly DesertFrame Live = new();
    private readonly List<DesertSite> _sites = new();
    private readonly MultiMesh[] _batches = new MultiMesh[DesertFrame.Species.Length];
    private readonly GArray _eyes = new();
#if DEBUG
    public GDict moving => Live.Snapshot();
    public int DustCount => Live.Dust.Count;
#endif
    public AudioStreamPlayer wings = new AudioStreamPlayer();
    public DeliveryRoute water_job;
    public Wildlife visitors = new Wildlife(new DesertSite { key = new Vector2I(1, 1), seed_id = 596, center = new Vector2(24, 42), wildlife = 2 }, new GArray());

    public override void _Ready()
    {
        wings.Stream = GD.Load<AudioStreamWav>("res://assets/audio/wings.wav");
        AddChild(wings);
        DesertFauna builder = new DesertFauna();
        GDict library = builder.build();
        builder.animals();
        builder.Free();
        foreach (Variant key in library.Keys)
        {
            MultiMesh multi = new MultiMesh();
            batch(multi, library[key].As<Mesh>());
            meshes[key] = multi;
            if (!DesertFrame.Species.Contains(key.AsString()))
            {
                _scenery.Add(key.AsString(), (multi, new List<Transform3D>()));
            }
        }
        for (int i = 0; i < _batches.Length; i++)
            _batches[i] = meshes[DesertFrame.Species[i]].As<MultiMesh>();
        QuadMesh puff = new QuadMesh();
        ShaderMaterial dust = new ShaderMaterial();
        dust.Shader = GD.Load<Shader>("res://shaders/plume.gdshader");
        puff.Material = dust;
        batch(airborne, puff, true);
    }

    public void batch(MultiMesh multi, Mesh mesh) => batch(multi, mesh, false);
    public void batch(MultiMesh multi, Mesh mesh, bool dust)
    {
        multi.TransformFormat = MultiMesh.TransformFormatEnum.Transform3D;
        multi.UseCustomData = dust;
        multi.Mesh = mesh;
        multi.InstanceCount = dust ? WHIRLS * PUFFS : 8;
        multi.VisibleInstanceCount = 0;
        MultiMeshInstance3D renderer = new MultiMeshInstance3D();
        renderer.Multimesh = multi;
        if (dust)
        {
            renderer.CastShadow = GeometryInstance3D.ShadowCastingSetting.Off;
        }
        AddChild(renderer);
    }

    public void clear()
    {
        wings.StreamPaused = false;
        wings.Stop();
        foreach (Variant multiValue in new GArray(meshes.Values))
        {
            MultiMesh multi = multiValue.As<MultiMesh>();
            multi.VisibleInstanceCount = 0;
        }
        airborne.VisibleInstanceCount = 0;
        groups.Clear();
        chart = new DesertMap();
        placed = -1;
        Live.Clear();
        _sites.Clear();
    }

    public void put(string key, Transform3D frame) => Live.Add(key, frame);

    internal void Display(DesertFrame frame) => frame?.Draw(_batches, airborne);

    public void place(GArray eyes)
    {
        _sites.Clear();
        foreach (var (_, poses) in _scenery.Values) poses.Clear();
        foreach (Variant key in new GArray(groups.Keys))
        {
            if (!chart.active.ContainsKey(key))
            {
                groups.Remove(key);
            }
        }
        foreach (Variant siteValue in new GArray(chart.active.Values))
        {
            DesertSite site = siteValue.As<DesertSite>();
            _sites.Add(site);
            if (site.wildlife != 0 && !groups.ContainsKey(site.key))
            {
                groups[site.key] = new Wildlife(site, chart.anchors);
            }
            double distance = DesertMap.distance_sq(site.center, eyes);
            foreach (var (kind, pose) in site.Landmarks)
            {
                if ((kind is "bush" or "stone") && distance > 235.0 * 235.0) continue;
                // A batch draws every copy at one level of detail. Sites beyond
                // the next few cells use the light version of the same model.
                bool far = distance > 150.0 * 150.0 && _scenery.ContainsKey(kind + "_far");
                _scenery[far ? kind + "_far" : kind].Poses.Add(pose);
            }
        }
        foreach (var (kind, pose) in chart.Trails.Visible) _scenery[kind].Poses.Add(pose);
        foreach (var (mesh, poses) in _scenery.Values)
        {
            if (poses.Count > mesh.InstanceCount) mesh.InstanceCount = poses.Count * 2;
            for (int i = 0; i < poses.Count; i++) mesh.SetInstanceTransform(i, poses[i]);
            mesh.VisibleInstanceCount = poses.Count;
        }
    }

    public string nearby(Vector3 p)
    {
        double best = 52.0 * 52.0;
        string label = "";
        foreach (var site in _sites)
        {
            float d = new Vector2(p.X, p.Z).DistanceSquaredTo(site.center);
            if (d < best)
            {
                label = site.title;
                best = d;
            }
        }
        return label;
    }

    public void sync(RideGame g)
    {
        chart = g.landscape;
        GArray eyes = _eyes;
        eyes.Clear();
        for (int i = 0; i < g.active; i++)
        {
            Vector3 p = g.riders[i].As<Machine>().p;
            eyes.Add(new Vector2(p.X, p.Z));
        }
        GArray riders = g.session.playing ? g.riders.Duplicate() : g.riders;
        if (g.session.playing)
        {
            if (g.session is RoomRide)
            {
                foreach (Variant peerValue in new GArray(((RoomRide)g.session).peers.Values))
                {
                    RoomRider peer = peerValue.As<RoomRider>();
                    riders.Add(peer.model);
                }
            }
            else if (g.session.remote != null)
            {
                riders.Add(g.session.remote);
                eyes.Add(new Vector2(g.session.remote.p.X, g.session.remote.p.Z));
            }
        }
        if (!g.audio_on)
        {
            wings.Stop();
        }
        step(g.sand, g.wild, eyes, riders, g.audio_on, g.active == 2);
    }

    public void step(Sand terrain, Vector2 wild, GArray eyes, GArray riders) => step(terrain, wild, eyes, riders, false);
    public void step(Sand terrain, Vector2 wild, GArray eyes, GArray riders, bool sound) => step(terrain, wild, eyes, riders, sound, false);
    public void step(Sand terrain, Vector2 wild, GArray eyes, GArray riders, bool sound, bool stereo)
    {
        if (chart.world_seed != terrain.world_seed)
        {
            groups.Clear();
            chart.reset(terrain, wild);
        }
        chart.refresh(terrain, eyes);
        if (placed != chart.revision)
        {
            place(eyes);
            placed = chart.revision;
        }
        // Only history frames that pass the 30 Hz recorder gate need copies.
        Live.Clear();
        var dust = Live.Dust;
        foreach (var site in _sites)
        {
            if (site.wildlife != 0)
            {
                Wildlife group = groups[site.key].As<Wildlife>();
                double dist = DesertMap.distance_sq(group.home, eyes);
                if (dist < 336.0 * 336.0)
                {
                    if (group.react(terrain.clock, riders) && group.flock && sound && dist < 52.0 * 52.0)
                    {
                        wings.Bus = !stereo ? "Master" : (group.home.DistanceSquaredTo(eyes[0].AsVector2()) == dist ? "Main left" : "Main right");
                        wings.VolumeDb = (float)(-6.0 - Math.Sqrt(dist) * .16);
                        wings.PitchScale = (float)(.87 + .031 * (site.seed_id % 9));
                        wings.Play();
                    }
                    group.animate(this, terrain, dist, riders);
                }
            }
            if (site.style is DesertMap.STEPPE or DesertMap.SCREE or DesertMap.ARCH)
            {
                tumble(site, terrain, eyes);
            }
            if (site.balloon && !terrain.storm)
            {
                balloon(site, terrain);
            }
            if (site.whirlwind && dust.Count < WHIRLS * PUFFS)
            {
                whirl(dust, site, terrain, eyes);
            }
        }
        if (water_job != null && DesertMap.distance_sq(new Vector2(23.0f, 42.0f), eyes) < 118.0 * 118.0)
        {
            double t = water_job.clock;
            for (int k = 0; k < 3; k++)
            {
                double drink = Mathf.SmoothStep(0.0, 1.0, water_job.water) * Mathf.SmoothStep(1.5, 10.0 + 1.92 * k, t - water_job.mill_time);
                double ease = drink * (1.0 - water_job.retreat);
                Vector2 dst = new Vector2((float)(22.26 + 1.26 * k), (float)(40.19 - .32 * (k % 2)));
                Vector2 start = new Vector2((float)(27.32 + 2.3 * k), (float)(26.3 - 2.81 * k));
                Vector2 pt = start.Lerp(dst, (float)ease);
                double facing = Math.Atan2(dst.X - start.X, dst.Y - start.Y) * (1.0 - Mathf.SmoothStep(.89, 1.0, ease));
                double walk = Math.Sin(ease * Math.PI);
                facing += Math.PI * Mathf.SmoothStep(.05, .63, water_job.retreat);
                visitors.oryx(this, terrain, pt, facing, t * 8.0 + k * 2.0, walk * .54, Math.Clamp(water_job.retreat, 0.0, 1.0), t + 2.2 * k);
            }
        }
        Display(Live);
    }

    public void balloon(DesertSite site, Sand terrain)
    {
        double t = terrain.clock;
        double phase = site.seed_id % 331 * .15;
        Vector2 p = site.center;
        if (site.key.Y == -1000000)
        {
            p = chart.anchors[site.key.X].AsVector2() + new Vector2(22.0f, 193.0f);
        }
        double h = terrain.@base(p.X, p.Y) + 33.0 + 8.0 * Math.Sin(.073 * t + phase);
        p += new Vector2((float)(18.0 * Math.Sin(t * .039 + phase)), (float)(18.0 * Math.Cos(t * .054 + phase)));
        Basis rotation = new Basis(Vector3.Up, (float)(t * .025 + phase)) * new Basis(Vector3.Back, (float)(.036 * Math.Sin(t * .51 + phase)));
        // Randi supplies all 32 bits, including the sign bit in a saved site.
        string envelope = Balloons[unchecked((uint)site.seed_id) % Balloons.Length];
        put(envelope, new Transform3D(rotation, new Vector3(p.X, (float)h, p.Y)));
    }

    private void whirl(SprayBuffer dust, DesertSite site, Sand terrain, GArray eyes)
    {
        double t = terrain.clock;
        double phase = site.seed_id % 405 * .148;
        Vector2 origin = site.center;
        if (site.key.Y == -1000000)
        {
            origin = chart.anchors[site.key.X].AsVector2() + new Vector2(-42.0f, 211.0f);
        }
        Vector2 p = origin + new Vector2((float)(41.0 * Math.Sin(t * .08 + phase)), (float)(26.0 * Math.Cos(t * .12 + phase)));
        double distance = Math.Sqrt(DesertMap.distance_sq(p, eyes));
        double density = Mathf.SmoothStep(9.0, 30.0, distance) * (1.0 - Mathf.SmoothStep(326.0, 475.0, distance));
        if (density <= .001)
        {
            return;
        }
        Vector3 @base = new Vector3(p.X, (float)terrain.@base(p.X, p.Y), p.Y);
        Vector3 air = terrain.air.LimitLength(8.0f);
        double scale_factor = terrain.storm ? 1.3 : .86 + .28 * Math.Sin(t * .25 + phase);
        for (int i = 0; i < PUFFS; i++)
        {
            double f = Mathf.PosMod(i * .618 + t * .22, 1.0);
            double angle = i * 2.396 + t * 4.0 - f * 7.3 + phase;
            Vector3 tube = new Vector3((float)Math.Cos(angle), 0.0f, (float)Math.Sin(angle)) * (float)(.69 + f * f * 5.3);
            Vector3 center = @base + (tube + Vector3.Up * 24.0f * (float)f + air * (float)f * (float)f * 1.7f) * (float)scale_factor;
            double size = (3.8 + 10.0 * f) * scale_factor;
            double depth = density * .18 * (1.0 - Mathf.SmoothStep(.44, 1.0, f));
            dust.add(center, new Vector3((float)size, (float)size, 1.0f), new Color((float)Mathf.PosMod(i * .337, 1.0), (float)Mathf.PosMod(i * .855, 1.0), (float)f, (float)depth));
        }
    }

    public void tumble(DesertSite site, Sand terrain, GArray eyes)
    {
        // Advect thistles with the same integrated gusts as the sand. Each
        // travels one cell before it fades, well outside its usual patch.
        Vector2 along = new Vector2(Sand.DOWNWIND.X, Sand.DOWNWIND.Z);
        Vector2 across = along.Orthogonal();
        Vector4 wind = terrain.wind_frame;
        for (int i = 0; i < 2; i++)
        {
            double offset = (site.seed_id % 179) + i * 43.0;
            double distance = Mathf.PosMod(wind.X * (.76 + .11 * i) + offset, 226.0) - 113.0;
            Vector2 p = site.center + along * (float)distance + across * (float)(wind.Y + Math.Sin(distance * .14 + offset) * 1.6);
            double range_sq = DesertMap.distance_sq(p, eyes);
            if (range_sq > 107.0 * 107.0)
            {
                continue;
            }
            double fade = (1.0 - Mathf.SmoothStep(89.0, 113.0, Math.Abs(distance))) * (1.0 - Mathf.SmoothStep(76.0, 107.0, Math.Sqrt(range_sq)));
            if (fade < .055)
            {
                continue;
            }
            double factor = fade * (.71 + .42 * i);
            double bounce = Math.Abs(Math.Sin(distance * 1.83)) * (.06 + Math.Abs(wind.Z) * .019);
            double y = terrain.@base(p.X, p.Y) + .39 * factor + bounce;
            Vector3 axis = new Vector3(along.Y, 0.0f, -along.X).Normalized();
            Basis basis = new Basis(axis, (float)(distance / (.39 * (.71 + .42 * i)))) * new Basis(Vector3.Up, (float)(offset + distance * .36));
            put("tumbleweed", new Transform3D(basis.Scaled(Vector3.One * (float)factor), new Vector3(p.X, (float)y, p.Y)));
        }
    }
}
