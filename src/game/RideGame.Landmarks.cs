#nullable disable
using Godot;
using Slipcrest.World;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    private Landmarks _landmarks;
    private GeyserField _geysers;
    private FallingWater _river;
    private RimFalls _rims;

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
            desert.AddChild(_rims = new RimFalls { Name = "rim_falls" });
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
        Span<Vector3> eyes = stackalloc Vector3[Math.Max(1, active)];
        for (int i = 0; i < eyes.Length; i++) eyes[i] = cameras[i].As<Camera3D>().Position;
        _landmarks.Animate(time + sand.sky_offset, desert.Dark);
        var friends = session is RoomRide room ? room.peers.Values.Select(peer => peer.As<RoomRider>().model.p) : [];
        _geysers.Animate(time + sand.sky_offset, riders.Select(rider => rider.As<Machine>().p).Concat(friends));
        _river.Animate(time + sand.sky_offset);
        _rims.Visible = loading || !desert.Rain.Showers.IsEmpty;
        _landmarks.Strewn?.Look(eyes, loading ? int.MaxValue : mode == Mode.GARAGE ? 60 : Hangs);
        _landmarks.Strewn?.Show(sand.soil.Rubble, eyes);
    }
}
