#nullable disable
using Godot;
using Slipcrest.World;

namespace Slipcrest.Runtime;

public partial class RideGame
{
    private Landmarks _landmarks;
    private Deadfall _deadfall;
    internal Deadfall Deadfall => _deadfall;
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
        _rims.Visible = loading || !desert.Rain.Showers.IsEmpty;
        _landmarks.Strewn?.Look(eyes, loading ? int.MaxValue : mode == Mode.GARAGE ? 60 : Hangs);
        _landmarks.Strewn?.Show(sand.soil.Rubble, _then, eyes);
        _deadfall.Show(sand.soil.Rubble, _then, eyes);
    }

    // The stones and trees as they were at the time that a replay shows.
    private Rubble.Stone[] _then;

    private void Scatter(double time)
    {
        int ago = (int)Math.Round((sand.clock - time) * 120);
        _then = ago > 0 ? sand.soil.Rubble?.Then(ago) : null;
    }

    private Vector3[] Eyes()
    {
        var eyes = new Vector3[Math.Max(1, active)];
        for (int i = 0; i < eyes.Length; i++) eyes[i] = cameras[i].As<Camera3D>().Position;
        return eyes;
    }

    private IEnumerable<Machine> Everybody()
    {
        foreach (var rider in Riders) yield return rider;
        if (session is RoomRide room)
            foreach (var peer in room.peers.Values) yield return peer.As<RoomRider>().model;
        else if (session.playing && session.remote != null) yield return session.remote;
    }

    /// <summary>Follow the trees that were ridden down. It goes before the woods, which leave them out.</summary>
    private void FollowTrees(double dt) => _deadfall?.Follow(sand, [.. Everybody().Select(m => (m.p, m.v))], (float)dt);

    // Behind a rider a tree may turn up this near. So far ahead it is a speck among others.
    private const float Behind = 60, Ahead = 600;
    private Func<Vector3, bool> _seen;

    /// <summary>Let trees grow again that were ridden down a minute ago.</summary>
    private void Regrow() => sand.soil.Rubble?.Grow(_seen ??= Seen);

    internal bool Seen(Vector3 place)
    {
        // Somebody of whom nothing is known yet may be anywhere.
        if (session is RoomRide { Complete: false }) return true;
        for (int i = 0; i < Math.Min(active, Cameras.Count); i++)
            if (Shows(Cameras[i])) return true;
        if (rear_view.camera != null && Shows(rear_view.camera)) return true;
        foreach (var m in Everybody())
            if (Sees(m.p, m.basis.Z, Ahead)) return true;
        return false;

        bool Shows(Camera3D eye) => Sees(eye.Position, -eye.Basis.Z, Math.Min(Ahead, eye.Far));

        // The widest screen shows less than 70 degrees to each side.
        bool Sees(Vector3 at, Vector3 nose, float reach)
        {
            var way = place - at;
            float far = way.Length();
            return far < Behind || far < reach && way.Dot(nose) > .34f * far;
        }
    }
}
