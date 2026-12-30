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
    // Rocks and camps beyond the first cells: the light mesh of each kind, how
    // far it reaches, and a node per site, so the renderer can cull them.
    private const float Close = 150, Reach = 2100;
    private readonly Dictionary<string, Mesh> _light = [];
    private readonly Dictionary<Vector2I, List<Landmark>> _skyline = [];
    private readonly Queue<Vector2I> _rim = new();
    private Vector2 _surveyed = Vector2.Inf;
    private sealed record Landmark(string Kind, Vector2 Center, Transform3D[] Poses, MultiMeshInstance3D Node);
    private static float Limit(string kind) => kind switch { "arch" or "spire" => 2000, "mast" => 900, "tent" or "shelter" => 700, _ => 520 };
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
    public Wildlife visitors = new Wildlife(new DesertSite { key = new Vector2I(1, 1), seed_id = 596, center = new Vector2(24, 42), wildlife = 2 });

    public override void _Ready()
    {
        wings.Stream = GD.Load<AudioStreamWav>("res://assets/audio/wings.wav");
        wings.Bus = "World";
        AddChild(wings);
        DesertFauna builder = new DesertFauna();
        GDict library = builder.build();
        builder.animals();
        builder.Free();
        foreach (Variant key in library.Keys)
        {
            if (key.AsString().EndsWith("_far"))
            {
                _light.Add(key.AsString()[..^4], library[key].As<Mesh>());
                continue;
            }
            MultiMesh multi = new MultiMesh();
            batch(multi, library[key].As<Mesh>(), false, DesertPlants.Near(key.AsString()));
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
    public void batch(MultiMesh multi, Mesh mesh, bool dust, float limit = 0)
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
        renderer.SetInstanceShaderParameter("limit", limit);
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
        Forget();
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
            if (!chart.Sites.ContainsKey(key.AsVector2I()))
            {
                groups.Remove(key);
            }
        }
        foreach (var site in chart.Sites.Values)
        {
            _sites.Add(site);
            if (site.wildlife != 0 && !groups.ContainsKey(site.key))
            {
                groups[site.key] = new Wildlife(site);
            }
            double distance = DesertMap.distance_sq(site.center, eyes);
            foreach (var (kind, pose) in site.Landmarks)
            {
                if (_light.ContainsKey(kind) ? distance <= Close * Close : InReach(kind, pose, eyes)) _scenery[kind].Poses.Add(pose);
            }
        }
        foreach (var landmarks in _skyline.Values)
            foreach (var landmark in landmarks) Stand(landmark, eyes);
        foreach (var (kind, pose) in chart.Trails.Visible)
            if (InReach(kind, pose, eyes)) _scenery[kind].Poses.Add(DesertPlants.Near(kind) > 0 ? pose : Sunk(pose, kind.StartsWith("route") ? 360 : 240, eyes));
        foreach (var (mesh, poses) in _scenery.Values)
        {
            if (poses.Count > mesh.InstanceCount) mesh.InstanceCount = poses.Count * 2;
            for (int i = 0; i < poses.Count; i++) mesh.SetInstanceTransform(i, poses[i]);
            mesh.VisibleInstanceCount = poses.Count;
        }
    }

    // A plant past its own limit is drawn by its far form. The list is made
    // again every 51 m of riding.
    private static bool InReach(string kind, in Transform3D pose, GArray eyes)
    {
        float limit = DesertPlants.Near(kind) + 75;
        return limit == 75 || DesertMap.distance_sq(new(pose.Origin.X, pose.Origin.Z), eyes) < limit * limit;
    }

    // Props sink away over the last part of their range instead of vanishing.
    private static Transform3D Sunk(in Transform3D pose, float limit, GArray eyes)
    {
        double d = Math.Sqrt(DesertMap.distance_sq(new(pose.Origin.X, pose.Origin.Z), eyes));
        float share = 1 - Mathf.SmoothStep(.70f * limit, limit, (float)d);
        return new(pose.Basis.Scaled(Vector3.One * Mathf.Max(.001f, share)), pose.Origin);
    }

    private static void Stand(Landmark landmark, GArray eyes)
    {
        double distance = Math.Sqrt(DesertMap.distance_sq(landmark.Center, eyes));
        float limit = Limit(landmark.Kind);
        landmark.Node.Visible = distance > Close && distance < limit;
        if (!landmark.Node.Visible || distance < .6 * limit) return;
        for (int i = 0; i < landmark.Poses.Length; i++) landmark.Node.Multimesh.SetInstanceTransform(i, Sunk(landmark.Poses[i], limit, eyes));
    }

    private void Forget()
    {
        foreach (var landmarks in _skyline.Values)
            foreach (var landmark in landmarks) landmark.Node.QueueFree();
        _skyline.Clear();
        _rim.Clear();
        _surveyed = Vector2.Inf;
    }

    /// <summary>Raise the rocks and camps on the skyline. A ride adds two cells
    /// a frame. After a jump to another place they all have to stand at once.</summary>
    private void Extend(Sand terrain, GArray eyes)
    {
        var eye = eyes[0].AsVector2();
        bool jump = eye.DistanceSquaredTo(_surveyed) > 400 * 400;
        if (eye.DistanceSquaredTo(_surveyed) > 88 * 88)
        {
            _surveyed = eye;
            const int size = World.Horizon.Cell;
            _rim.Clear();
            foreach (var key in _skyline.Keys.ToArray())
            {
                if (DesertMap.distance_sq(((Vector2)key + Vector2.One * .5f) * size, eyes) < (Reach + 300) * (Reach + 300)) continue;
                foreach (var landmark in _skyline[key]) landmark.Node.QueueFree();
                _skyline.Remove(key);
            }
            for (int n = 0; n < eyes.Count; n++)
            {
                var low = (Vector2I)((eyes[n].AsVector2() - Vector2.One * Reach) / size).Floor();
                for (int j = 0; j <= 2 * Reach / size; j++)
                    for (int i = 0; i <= 2 * Reach / size; i++)
                    {
                        var key = low + new Vector2I(i, j);
                        if (!_skyline.ContainsKey(key) && DesertMap.distance_sq(((Vector2)key + Vector2.One * .5f) * size, eyes) < Reach * Reach) _rim.Enqueue(key);
                    }
            }
        }
        for (int i = 0; _rim.Count > 0 && (jump || i < 2); i++)
        {
            var key = _rim.Dequeue();
            if (!_skyline.ContainsKey(key)) _skyline.Add(key, Raise(terrain, key, eyes));
        }
    }

    private List<Landmark> Raise(Sand terrain, Vector2I key, GArray eyes)
    {
        List<Landmark> result = [];
        foreach (var stop in terrain.vegetation.Horizon.At(terrain, key))
            foreach (var props in stop.Props.GroupBy(prop => prop.Kind))
            {
                if (!_light.TryGetValue(props.Key, out var mesh)) continue;
                var poses = props.Select(prop => prop.Pose).ToArray();
                var multi = new MultiMesh { TransformFormat = MultiMesh.TransformFormatEnum.Transform3D, Mesh = mesh, InstanceCount = poses.Length };
                for (int i = 0; i < poses.Length; i++) multi.SetInstanceTransform(i, poses[i]);
                var node = new MultiMeshInstance3D { Multimesh = multi, CastShadow = GeometryInstance3D.ShadowCastingSetting.Off };
                AddChild(node);
                result.Add(new(props.Key, stop.Center, poses, node));
                Stand(result[^1], eyes);
            }
        return result;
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
        step(g.sand, eyes, riders, g.audio_on, g.active == 2);
    }

    public void step(Sand terrain, GArray eyes, GArray riders) => step(terrain, eyes, riders, false, false);
    public void step(Sand terrain, GArray eyes, GArray riders, bool sound, bool stereo)
    {
        if (chart.world_seed != terrain.world_seed)
        {
            groups.Clear();
            Forget();
            chart.reset(terrain);
        }
        chart.refresh(terrain, eyes);
        Extend(terrain, eyes);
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
            p = Places.All[site.key.X].At + new Vector2(22.0f, 193.0f);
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
            origin = Places.All[site.key.X].At + new Vector2(-42.0f, 211.0f);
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
