using Godot;
using Slipcrest.Simulation.Weather;
using static System.Math;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Simulation.Terrain;

public partial class SandSimulation
{
    private const double FreshTime = 20;
    private long _settled;
    public Vector4 WindFrame { get; private set; }
    public Vector3 Air { get; set; }
    public double Slid { get; private set; }
    public double Blown { get; private set; }
    public int Lane { get; set; }
    public int LocalLane { get; set; }

    public void ResumeWind()
    {
        Lane = LocalLane = 0;
        foreach (var patch in _lanes)
        {
            patch.Strip = 0;
            patch.Stamp = Clock + FreshTime;
        }
    }

    public GArray WindState()
    {
        var state = new GArray();
        foreach (var patch in _lanes)
        {
            using var row = new GArray { patch.Key, patch.Stamp, patch.Strip };
            state.Add(row);
        }
        return state;
    }

    public void RestoreWind(GArray rows, int lane, int local)
    {
        foreach (var item in rows)
        {
            using var row = item.AsGodotArray();
            if (!_resident.TryGetValue(row[0].AsVector2I(), out var patch)) continue;
            patch.Stamp = row[1].AsDouble();
            patch.Strip = row[2].AsInt32();
        }
        Lane = lane;
        LocalLane = local;
    }

    internal long WindSeed { get; set; }
    // A standing dust storm, storms that roam with showers behind them, or nothing but thunderstorms.
    internal bool Storm, FrontsEnabled, Monsoon;
    internal readonly Rain Weather = new();
    internal StormFront Front { get; private set; }
    // The shared sky clock is absolute, even across day and ocean cycles.
    // Keep ages, settling and checkpoint times on the local tick clock.
    internal double SeaClock => Clock + SkyOffset;
    internal double SkyOffset { get; set; }

    // Air and WindFrame hold the steady wind. These add the storm at a point.
    internal Vector4 FlowAt(Vector3 p) => FlowAt(Clock, p);
    internal Vector4 FlowAt(double t, Vector3 p)
    {
        var front = FrontAt(t);
        return Airflow(t + SkyOffset, Storm) + new Vector4((float)front.Travel(p), 0, (float)front.Gust(p), 0);
    }

    internal Vector3 AirAt(Vector3 p) => Air + Front.Path * (float)Front.Gust(p);
    internal Vector4 WindSince(double age, Vector3 p)
    {
        var then = FlowAt(Clock - age, p);
        // Every storm counts its own travel from zero.
        if (FrontAt(Clock - age).Pass != Front.Pass) then.X -= (float)FrontAt(Clock - age).Travel(p);
        return FlowAt(p) - then;
    }
    internal double Veil(Vector3 p) => Storm ? 1 : Front.Veil(p);
    internal StormFront FrontAt(double t) => FrontsEnabled ? StormFront.At(t + SkyOffset, WindSeed) : default;

    /// <summary>Whether a storm moves the sand here right now, so that nothing on it may rest.</summary>
    internal bool Shifting(double x, double z) => _surface != null
        && Abs(Drifts.Height(x, z, Drifts.Lie(SeaClock + .1, WindSeed, FrontsEnabled)) - Drifts.Height(x, z, _surface.Lie)) > 1e-4;

    /// <summary>Wind, storm and rain of this moment, for the flags, the offset and the seed above.</summary>
    public void SampleAir()
    {
        WindFrame = Airflow(SeaClock, Storm);
        Front = FrontAt(Clock);
        if (Weather.Gather(SeaClock, WindSeed, FrontsEnabled, Monsoon)) Array.Clear(_churned);
        if (_surface != null) _surface.Lie = Drifts.Lie(SeaClock, WindSeed, FrontsEnabled);
        Air = StormFront.Downwind * WindFrame.Z + StormFront.Crosswind * WindFrame.W;
    }

    private void Strip(Patch patch, int patches)
    {
        if (Clock < patch.Stamp) return;
        int row = patch.Strip * 73;
        patch.Strip = (patch.Strip + 1) & 127;
        if (patch.Strip == 0) patch.Stamp = Clock + Max(0, 4 - patches * (128.0 / 120));
        Blown += Erode(patch, row, patches);
    }

    // Alternate between local riders, visiting 25 patches near each.
    // The network stream records this key so replicas follow the same order.
    public void WindAt(Vector2I key, int slots)
    {
        if (Clock < FreshTime || _lanes.Count < 96 || slots <= 0) return;
        LocalLane = (LocalLane + 1) % (25 * slots);
        int index = (LocalLane / slots * 7) % 25;
        key += new Vector2I(index % 5 - 2, index / 5 - 2);
        if (_resident.TryGetValue(key, out var patch)) Strip(patch, 25 * slots);
    }

    public void Settle(double dt, int budget)
    {
        if (dt <= 0) return;
        Clock += dt;
        SampleAir();
        if (Clock >= FreshTime && _lanes.Count > 0)
        {
            // Keep a sleeping page hot for a short run of strips. Rotating
            // every tick would reload 144 KiB per tick on a long ride.
            if (Lane >= _lanes.Count || (_lanes[Lane].Strip & 15) == 0 || Clock < _lanes[Lane].Stamp)
                Lane = (Lane + 1) % _lanes.Count;
            Strip(_lanes[Lane], _lanes.Count);
        }
        if (_shore.Count > 0) Swash();
        if (_slides.Count > 0) Slid = Cascade(_slides, Clock, Slid);
        if (_grains.Count > 0) Tossed = Fly(_grains, Clock, Tossed);
        bool undercut = false;
        foreach (var front in _slides)
        {
            if (!front.undercut) continue;
            undercut = true;
            break;
        }
        Relax(dt, budget, _grains.Count > 0, _slides.Count > 0, undercut, Edits - _settled);
        _settled = Edits;
        // For a guest they go on in the ticks that it plays ahead.
        if (Stream is not { Authority: false }) _rubble?.Step((float)dt);
    }
}
