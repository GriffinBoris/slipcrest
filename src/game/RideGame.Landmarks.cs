#nullable disable
using Godot;
using Slipcrest.World;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    private Landmarks _landmarks;
    private Deadfall _deadfall;
    private GeyserField _geysers;
    private FallingWater _river;

    // New batches of loose pieces per frame of a ride. A square is hung long
    // before anybody can tell its stones apart.
    private const int Hangs = 6;

    /// <summary>One landmark per frame, while workers lay out what the ride needs.</summary>
    private void PrepareLandmarks(LoadingSteps steps)
    {
        Task ground = null;
        IEnumerator<(Landmarks.Site Site, LandmarkModel Model, Simulation.Terrain.Passage Passage)> sites = null;
        steps.Add("Surveying the landmarks", 3, () =>
        {
            desert.AddChild(_landmarks = new Landmarks { Name = "landmarks" });
            desert.AddChild(_geysers = new GeyserField { Name = "geysers" });
            desert.AddChild(_river = new FallingWater { Name = "falls" });
            desert.AddChild(_deadfall = new Deadfall { Name = "deadfall" });
            ground = Task.Run(() => (Groundwork.Solids, Groundwork.Dug));
        });
        steps.Add("Raising the landmarks", 8, () =>
        {
            if (!ground.IsCompleted) return false;
            ground.GetAwaiter().GetResult();
            sites ??= Groundwork.Sites.GetEnumerator();
            if (!sites.MoveNext()) return true;
            _landmarks.Raise(sites.Current.Site, sites.Current.Model, Groundwork.Ground, Landmarks.Soil, sites.Current.Passage);
            return false;
        });
        steps.Add("Strewing stones and driftwood", 3, () => _landmarks.Strew());
    }

    /// <summary>Turn the mills and lamps and hang what lies around the cameras. At
    /// a loading screen everything has to be there at once.</summary>
    private void ShowLandmarks(double time)
    {
        if (_landmarks == null) return;
        var eyes = Eyes();
        _landmarks.Animate(time + sand.sky_offset, desert.Dark);
        var friends = session is RoomRide room ? room.peers.Values.Select(peer => peer.As<RoomRider>().model.p) : [];
        _geysers.Animate(time + sand.sky_offset, riders.Select(rider => rider.As<Machine>().p).Concat(friends));
        _river.Animate(time + sand.sky_offset);
        _landmarks.Strewn?.Look(eyes, loading ? int.MaxValue : mode == Mode.GARAGE ? 60 : Hangs);
        _landmarks.Strewn?.Show(sand.soil.Rubble, eyes);
    }

    private Vector3[] Eyes()
    {
        var eyes = new Vector3[Math.Max(1, active)];
        for (int i = 0; i < eyes.Length; i++) eyes[i] = cameras[i].As<Camera3D>().Position;
        return eyes;
    }

    /// <summary>Show the trees that were ridden down. It goes before the woods, which leave them out.</summary>
    private void ShowDeadfall(double dt)
    {
        if (_deadfall == null) return;
        var machines = session is RoomRide room ? riders.Select(rider => rider.As<Machine>()).Concat(room.peers.Values.Select(peer => peer.As<RoomRider>().model)) : riders.Select(rider => rider.As<Machine>());
        _deadfall.Follow(sand, [.. machines.Select(m => (m.p, m.v))]);
        _deadfall.Show(sand, null, Eyes(), dt);
    }
}
