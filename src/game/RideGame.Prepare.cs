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
            // Dropping below native resolution changes framebuffer samples
            // and shadow layouts. Draw both before adaptive scaling takes over.
            if (high && prefs.Adaptive && !prefs.fallback)
            {
                steps.Add("Preparing adaptive quality", 1, () =>
                    prefs.ApplyScale(this, prefs.scale >= RidePreferences.FULL ? RidePreferences.BALANCED : 1));
                PrepareTier(steps);
                steps.Add("Restoring ride quality", 1, () => prefs.apply_scale(this));
            }
            PrepareTier(steps);
        }
        else steps.Add("Settling the ground", 5, SettleViews);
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

    private void PrepareTier(LoadingSteps steps)
    {
        PreparePlaces(steps, SurveyView);
        steps.Add("Preparing the night sky", 3, () => desert.conditions(2, 0, riders));
        steps.Add("Preparing wind and dust", 3, () => desert.conditions(3, 0, riders));
        steps.Add("Setting the light", 2, () => desert.conditions(weather, 0, riders));
        steps.Add("Settling the ground", 5, SettleViews);
        PrepareVehicles(steps);
        steps.Add("Preparing spray and wildlife", 4, () => _samples = DrawBatches());
        steps.Add("Clearing the view", 1, ClearSamples);
    }

    // Render representative terrain in the actual subviewports behind the
    // opaque cover. Neither the vehicles nor the simulation clock move.
    private void SurveyView(Place start)
    {
        var forward = Vector3.Back.Rotated(Vector3.Up, start.Heading);
        // Look a short ride beyond the clearing where the vehicles spawn.
        var ahead = start.At + new Vector2(forward.X, forward.Z) * 20;
        for (int i = 0; i < active; ++i)
        {
            var point = ahead + new Vector2(i * 90, 0);
            var ground = new Vector3(point.X, (float)sand.@base(point.X, point.Y), point.Y);
            var camera = cameras[i].As<ChaseCamera>();
            camera.Position = ground + Vector3.Up * 4 - forward * 6;
            camera.LookAt(ground + forward * 12);
            var field = fields[i].As<GroundMesh>();
            field.plants.Preview = Neighbours(start.Id);
            field.sync(ground);
            field.plants.Preview = null;
        }
        _ocean.Display(sand.clock + sand.sky_offset);
        ShowLandmarks(sand.clock);
    }

    private void SettleViews()
    {
        sand.soil.PreparePages();
        if (!training && @event.kind == RideEvents.FREE)
            landscape.follow(sand, session.playing && session.remote != null ? session.pair(this) : riders);
        foreach (Variant camera in cameras) camera.As<ChaseCamera>().initialized = false;
        update_scene(1.0 / 60);
    }

    // A live batch can still be out of view. Draw one of each layout
    // in front of the camera, including shadow casters and dry tyre spray.
    private Node3D DrawBatches()
    {
        var samples = new Node3D();
        desert.AddChild(samples);
        var camera = cameras[0].As<ChaseCamera>();
        samples.Position = camera.Position - camera.Basis.Z * 3;
        samples.AddChild(new WormView());
        // Keep the woven texture and ImmediateMesh for the first recovery.
        if (!tow.attached)
        {
            if (tow.ribbon == null) tow._make_gear();
            tow.Position = samples.Position;
            tow._draw_belt([Vector3.Zero, Vector3.Back], Vector3.Right);
            tow.Visible = true;
        }
        var drawn = new HashSet<(Mesh, Material, GeometryInstance3D.ShadowCastingSetting, bool, bool)>();
        foreach (var node in desert.FindChildren("*", "MultiMeshInstance3D", true, false))
        {
            var source = (MultiMeshInstance3D)node;
            var batch = source.Multimesh;
            if (batch?.Mesh == null || !drawn.Add((batch.Mesh, source.MaterialOverride, source.CastShadow,
                batch.UseCustomData, batch.UseColors))) continue;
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
        // The mirror has its own single-sample framebuffer even on MSAA rides.
        if (active == 1) rear_view.Render(this, riders[0].As<Machine>());
        desert.WarmStorm();
        return samples;
    }

    private void ClearSamples()
    {
        _samples?.Free();
        _samples = null;
        if (!tow.attached) tow.Visible = false;
        if (rear_view.view != null) rear_view.reset();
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
