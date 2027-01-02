using Godot;
using Slipcrest.Audio;
using Slipcrest.Camera;
using Slipcrest.Rendering.Terrain;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    private LoadingSteps? _steps;
    private Node2D? _cover;
    private float _fade;
    private int _syncTicks;
    private bool _drawn;
    private void OnDrawn() => _drawn = true;
    private bool _initialized;
    public bool loading => _steps != null || _fade > 0;
    private bool Interactive => !demo && DisplayServer.GetName() != "headless";

    private void BeginLoading(LoadingSteps steps)
    {
        if (_cover == null)
        {
            var layer = new CanvasLayer { Layer = 100 };
            AddChild(layer);
            _cover = GD.Load<GDScript>("res://src/ui/loading.gd").New().As<Node2D>();
            layer.AddChild(_cover);
        }
        _drawn = false;
        RenderingServer.FramePostDraw += OnDrawn;
        _steps = steps;
        _cover.Modulate = Colors.White;
        _cover.Visible = true;
        _cover.Set("stage", steps.Label);
        _cover.Set("progress", 0);
    }

    private void LoadFrame(double dt)
    {
        if (_steps == null)
        {
            if (_fade == 1 && session.playing && sand is RideSand ride)
            {
                bool ready = ride is RoomSand room ? room.Sync.Ready : session.link.hosting || ride.Sky.Ready;
                if (!ready && session is RoomRide { warned_version: true })
                {
                    session.link.stop(FriendLink.Incompatible);
                    session._lost(this);
                    CancelEntry();
                    return;
                }
                if (ride is RoomSand group ? !group.Sync.Enter(group, _syncTicks) : !ready && _syncTicks < RoomRepair.WaitTicks)
                {
                    _cover!.Set("stage", "Synchronizing with riders");
                    return;
                }
                if (ride is RoomSand riding) riding.Sync.Show();
                else ride.Sky.Show();
                update_scene(0);
            }
            _fade = Math.Max(0, _fade - (float)dt * 6);
            _cover!.Modulate = new Color(1, 1, 1, _fade);
            if (_fade == 0)
            {
                _cover.Visible = false;
                prefs.last_frame_us = (long)Time.GetTicksUsec();
                ReportLost();
            }
            return;
        }
        if (!_drawn) return;
        _drawn = false;
        bool done;
        try
        {
            done = _steps.Advance();
        }
        catch (Exception error)
        {
            GD.PushError($"Loading failed during {_steps.Label}: {error}");
            shutdown(1);
            return;
        }
        _cover!.Set("progress", _steps.Progress);
        if (!done)
        {
            _cover.Set("stage", _steps.Label);
            return;
        }
        RenderingServer.FramePostDraw -= OnDrawn;
        _steps = null;
        if (mode == Mode.RIDE) _preparedViews = Math.Max(_preparedViews, active);
        _syncTicks = 0;
        _fade = 1;
    }

    private void CancelEntry()
    {
        if (_steps != null) RenderingServer.FramePostDraw -= OnDrawn;
        _steps = null;
        ClearSamples();
        _fade = 0;
        _cover!.Visible = false;
        ReportLost();
    }

    // Retain the requested resources so subsequent loads in constructors,
    // vehicle swaps and distant views are cache hits, including in a PCK.
    private readonly List<Resource> _assets = [];
    private readonly Queue<string> _pending = [];
    private readonly List<string> _requests = [];

    private void FindAssets(string directory)
    {
        foreach (string entry in ResourceLoader.ListDirectory(directory))
        {
            string path = directory.PathJoin(entry);
            if (entry.EndsWith('/')) FindAssets(path);
            else if (Path.GetExtension(path) is ".glb" or ".res" or ".png" or ".hdr" or ".jpg" or ".gdshader")
            {
                _pending.Enqueue(path);
            }
        }
    }

    private bool CollectAssets()
    {
        for (int i = _requests.Count - 1; i >= 0; i--)
        {
            string path = _requests[i];
            if (ResourceLoader.LoadThreadedGetStatus(path) == ResourceLoader.ThreadLoadStatus.InProgress) continue;
            _assets.Add(ResourceLoader.LoadThreadedGet(path) ?? throw new InvalidDataException(path));
            _requests.RemoveAt(i);
        }
        // Limit concurrent uploads. Asking for the entire library at once
        // blocks a single draw on all the textures completed by the workers.
        while (_requests.Count < 6 && _pending.TryDequeue(out string? next))
        {
            if (ResourceLoader.LoadThreadedRequest(next) != Error.Ok) throw new InvalidDataException(next);
            _requests.Add(next);
        }
        return _requests.Count == 0;
    }

    private void PrepareAssets(LoadingSteps steps)
    {
        Task? workers = null;
        Shader[]? shaders = null;
        int nextShader = 0;
        steps.Add("Reading the landscape", 3, () =>
        {
            workers = Task.WhenAll(Task.Run(_warm_simulation), Task.Run(AudioBank.Prepare));
            FindAssets("res://assets");
            CollectAssets();
        });
        steps.Add("Preparing shaders", 4, () =>
        {
            FindAssets("res://shaders");
            CollectAssets();
        });
        IslandMaps.Prepare(steps);
        ForestView.Prepare(steps);
        steps.Add("Sifting the sand", 2, () => GroundMesh.sand_table ??= SandDetail.CreateTable());
        steps.Add("Loading models and textures", 16, () =>
        {
            bool done = CollectAssets();
            steps.Report(_assets.Count, _assets.Count + _pending.Count + _requests.Count);
            return done;
        });
        // Godot loads shader source on the resource workers but creates the
        // backend shader lazily. Request one per draw before binding materials.
        steps.Add("Compiling shaders", 14, () =>
        {
            shaders ??= _assets.OfType<Shader>().ToArray();
            if (nextShader < shaders.Length) _ = shaders[nextShader++].GetRid();
            steps.Report(nextShader, shaders.Length);
            return nextShader == shaders.Length;
        });
        steps.Add("Preparing engines and suspension", 5, () =>
        {
            if (!workers!.IsCompleted) return false;
            workers.GetAwaiter().GetResult();
            return true;
        });
        if (GroundMesh.rings == null)
        {
            steps.Add("Building the terrain", 4, () => GroundMesh.rings = GroundMesh.clipmap());
            steps.Add("Building distant terrain", 2, () => GroundMesh.reduced = GroundMesh.clipmap(true));
            steps.Add("Tracing shadows", 2, () => GroundMesh.shade_rings = GroundMesh.clipmap(false, true));
            steps.Add("Tracing distant shadows", 1, () => GroundMesh.shade_reduced = GroundMesh.clipmap(true, true));
        }
    }

    // Draw the actual material and mesh combinations, one per frame. Each
    // sample lives only until its draw. The profile and player slots stay put.
    private void PrepareVehicles(LoadingSteps steps)
    {
        int model = 0;
        steps.Add("Preparing vehicles", 4, () =>
        {
            ClearSamples();
            if (model == RIDES.Count) return true;
            var machine = new Machine(sand, model, builds[0].AsGodotArray()[model].AsGodotArray());
            var rider = riders[0].As<Machine>();
            machine.p = rider.p;
            machine.basis = rider.basis;
            var sample = new VehicleRig();
            desert.AddChild(_samples = sample);
            sample.setup(machine, false);
            sample.sync();
            steps.Report(++model, RIDES.Count);
            return false;
        });
    }

    private void PreparePreviews(LoadingSteps steps)
    {
        PrepareVehicles(steps);
        steps.Add("Opening the workshop", 2, () =>
        {
            bay.show_vehicle(sand, Overlook);
            bay.orbit(cameras[0].As<ChaseCamera>(), 0, riders[0].As<Machine>(), false);
        });
        PreparePlaces(steps, start =>
        {
            bay.Visible = false;
            OrbitMenu(start.Id);
        });
        steps.Add("Returning to the garage", 1, orbit_menu);
    }

    private static void PreparePlaces(LoadingSteps steps, Action<Place> visit)
    {
        int place = 0;
        steps.Add("Scouting drop zones", 5, () =>
        {
            visit(Places.All[place++]);
            steps.Report(place, Places.All.Length);
            return place == Places.All.Length;
        });
    }

    // A change of materials can schedule more work on the following draw.
    // Wait for consecutive completed draws with stable pipeline counters.
    private static Func<bool> WaitForDraws()
    {
        int stable = 0;
        ulong previous = ulong.MaxValue;
        return () =>
        {
            ulong count = RenderingServer.GetRenderingInfo(RenderingServer.RenderingInfo.PipelineCompilationsDraw)
                + RenderingServer.GetRenderingInfo(RenderingServer.RenderingInfo.PipelineCompilationsSurface)
                + RenderingServer.GetRenderingInfo(RenderingServer.RenderingInfo.PipelineCompilationsMesh)
                + RenderingServer.GetRenderingInfo(RenderingServer.RenderingInfo.PipelineCompilationsCanvas)
                + RenderingServer.GetRenderingInfo(RenderingServer.RenderingInfo.PipelineCompilationsSpecialization);
            stable = previous == count ? stable + 1 : 0;
            previous = count;
            return stable >= 2;
        };
    }
}
