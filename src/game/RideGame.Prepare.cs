using Godot;
using Slipcrest.Camera;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    private int _preparedViews;
    private int _replayViews;
    private Node3D? _samples;

    private void PrepareRide(int? driver)
    {
        var steps = new LoadingSteps();
        if (driver.HasValue) steps.Add("Getting the riders ready", 4, () => BuildRide(driver.Value));
        int count = joining_rescue || layout != 0 ? 2 : 1;
        if (_preparedViews < count)
        {
            steps.Add("Growing the forest", 6, () => SurveyView(Places.River));
            steps.Add("Lighting the shoreline", 5, () => SurveyView(Places.Beach));
            steps.Add("Reaching the slots", 3, () => SurveyView(Places.Slots));
            steps.Add("Preparing the night sky", 3, () => desert.conditions(2, 0, riders));
            steps.Add("Preparing wind and dust", 3, () => desert.conditions(3, 0, riders));
            steps.Add("Setting the light", 2, () => desert.conditions(weather, 0, riders));
        }
        steps.Add("Settling the ground", 5, SettleViews);
        if (_preparedViews < count)
        {
            steps.Add("Preparing spray and wildlife", 4, () => _samples = DrawBatches());
            steps.Add("Clearing the view", 1, () =>
            {
                _samples!.Free();
                _samples = null;
            });
        }
        if (!session.playing && _replayViews < count)
        {
            steps.Add("Preparing the replay", 2, () =>
            {
                mode = Mode.REPLAY;
                replay.open(this, menu_pad);
            });
            steps.Add("Setting the camera", 2, () =>
            {
                replay.close(this);
                mode = Mode.RIDE;
                _replayViews = active;
            });
        }
        steps.Add("Starting engines", 2, () =>
        {
            sound_start_frame = 0;
            update_scene(0);
            ui.QueueRedraw();
        });
        steps.Add("Drawing the trail", 4, WaitForDraws());
        BeginLoading(steps);
    }

    // Render representative terrain in the actual subviewports behind the
    // opaque cover. Neither the vehicles nor the simulation clock move.
    private void SurveyView(int place)
    {
        for (int i = 0; i < active; ++i)
        {
            var point = Places.Get(place).At + new Vector2(i * 90, 0);
            var ground = new Vector3(point.X, (float)sand.@base(point.X, point.Y), point.Y);
            var camera = cameras[i].As<ChaseCamera>();
            camera.Position = ground + new Vector3(0, 5, 9);
            camera.LookAt(ground);
            fields[i].As<GroundMesh>().sync(ground);
        }
        _ocean.Sync(this, sand.clock);
    }

    private void SettleViews()
    {
        if (!training && @event.kind == RideEvents.FREE)
            landscape.follow(sand, session.playing && session.remote != null ? session.pair(this) : riders);
        foreach (Variant camera in cameras) camera.As<ChaseCamera>().initialized = false;
        update_scene(1.0 / 60);
    }

    // Inactive batches (e.g. a dry tyre's spray) otherwise compile on first
    // use. Submit one instance of their real layout without editing live data.
    private Node3D DrawBatches()
    {
        var samples = new Node3D();
        desert.AddChild(samples);
        var camera = cameras[0].As<ChaseCamera>();
        samples.Position = camera.Position - camera.Basis.Z * 3;
        foreach (var node in desert.FindChildren("*", "MultiMeshInstance3D", true, false))
        {
            var source = (MultiMeshInstance3D)node;
            var batch = source.Multimesh;
            if (batch?.Mesh == null || (batch.VisibleInstanceCount != 0 && batch.InstanceCount != 0)) continue;
            var sample = new MultiMesh
            {
                TransformFormat = MultiMesh.TransformFormatEnum.Transform3D,
                UseCustomData = batch.UseCustomData, UseColors = batch.UseColors,
                Mesh = batch.Mesh, InstanceCount = 1
            };
            sample.SetInstanceTransform(0, Transform3D.Identity);
            samples.AddChild(new MultiMeshInstance3D
            {
                Multimesh = sample, MaterialOverride = source.MaterialOverride,
                CastShadow = source.CastShadow, CustomAabb = new Aabb(-Vector3.One, Vector3.One * 2)
            });
        }
        desert.WarmStorm();
        return samples;
    }

    private bool DistantTravel()
    {
        if (_cover == null || mode != Mode.RIDE || fields.Count != active) return false;
        for (int i = 0; i < active; ++i)
        {
            var target = session is RoomRide room ? room.focus(this) : riders[i].As<Machine>();
            var delta = target.p - fields[i].As<GroundMesh>().Position;
            if (delta.X * delta.X + delta.Z * delta.Z > 120 * 120) return true;
        }
        return false;
    }
}
