using Godot;
using Slipcrest.Audio;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Runtime;

public partial class EngineSound
{
    private double _wildlife, _weather, _camp, _gust;
    private int _count = -1, _gate;
    private bool _finished;

    private static double Near(Vector2 at, Vector2 source, double radius) =>
        1 - Smooth(radius * .15, radius, source.DistanceTo(at));

    private double Bearing(Vector2 toSource, double fallback)
    {
        if (_right == Vector3.Zero) return fallback;
        var direction = toSource.Normalized();
        return .64 * (_right.X * direction.X + _right.Z * direction.Y);
    }

    private static Vector2 Seaward(Vector2 at) => new(
        Island.Shore(at.X - 12, at.Y).X - Island.Shore(at.X + 12, at.Y).X,
        Island.Shore(at.X, at.Y - 12).X - Island.Shore(at.X, at.Y + 12).X);

    private void Ambience(Machine m, double dt, bool helmet)
    {
        var point = new Vector2(m.p.X, m.p.Z);
        // Metres to the waterline, and how much of the swell comes in there.
        var shore = Island.Shore(point.X, point.Y);
        double surf = .35 + .65 * shore.Y;
        double sea = surf * (1 - Smooth(30, 335, Abs(shore.X)));
        double beach = surf * (1 - Smooth(4, 96, Abs(shore.X)));
        double creek = 0, marsh = 0;
        // Listen out to 24 metres for moving water and wet ground.
        for (int i = 0; i < 5; i++)
        {
            var ear = point + (i == 0 ? default : Vector2.FromAngle(i * Mathf.Pi / 2) * 24);
            double part = i == 0 ? 1 : .6;
            creek = Max(creek, part * Smooth(.1, .9, Island.Flow(ear.X, ear.Y).Length()));
            marsh = Max(marsh, part * Island.Moisture(ear.X, ear.Y) *
                Min(1, 1.6 * (Island.Share(ear.X, ear.Y, Soil.Mud) + Island.Share(ear.X, ear.Y, Soil.Litter))));
        }
        marsh = Smooth(.15, .7, marsh) * (1 - beach);
        double trees = 0;
        for (int i = -1; i <= 1; i++)
            trees = Max(trees, CoastalForest.Habitat(point.X + i * 24, point.Y));
        double camp = 0;
        if (_game?.life != null)
        {
            foreach (var site in _game.life.chart.Sites.Values)
                if (site.style == DesertMap.CAMP) camp = Max(camp, Near(point, site.center, 118));
        }
        else
        {
            foreach (ref readonly var place in Places.All)
                if (place.Camp) camp = Max(camp, Near(point, place.At, 118));
        }
        // Walls close by give the engine back. Open rock does not.
        double here = Island.Height(point.X, point.Y), walls = 0;
        for (int i = 0; i < 4; i++)
        {
            var side = Vector2.FromAngle(i * Mathf.Pi / 4) * 34;
            walls = Max(walls, Min(Island.Height(point.X + side.X, point.Y + side.Y), Island.Height(point.X - side.X, point.Y - side.Y)) - here);
        }
        _mix.Canyon = Smooth(6, 22, walls);
        _mix.Woods = trees;
        bool night = _game?.weather == 2 || _game?.weather == DesertSky.CYCLE && _game.desert.lamp_needed;
        var air = m.sand.air_at(m.p);
        double wind = Smooth(2, 18, air.Length()) * (1 - .64 * trees);
        double rush = Smooth(3, 37, (m.v - air).Length());
        // The front rumbles across the dunes well before it arrives.
        double storm = Max(m.sand.veil(m.p), .6 * m.sand.soil.Front.Roar(m.p));
        double high = Smooth(30, 130, m.p.Y);
        Loop(Clip.Breeze, Bus.World, (.12 + .08 * high) * (1 - wind * .76), .88 + wind * .24);
        Loop(Clip.Wind, Bus.World, rush * (helmet ? .39 : .26), .78 + .45 * rush);
        Loop(Clip.Gale, Bus.World, .32 * Max(storm, wind));
        Loop(Clip.Blowing, Bus.World, .15 * wind * (1 - marsh));
        Loop(Clip.Surf, Bus.World, .42 * beach, 1, Bearing(Seaward(point), .35));
        Loop(Clip.Ocean, Bus.World, .28 * sea * (1 - .7 * beach), .93, -.23);
        Loop(Clip.Creek, Bus.World, .31 * creek, 1, -.32);
        Loop(Clip.Marsh, Bus.World, .12 * marsh, .98, .23);
        Loop(Clip.Leaves, Bus.World, .24 * trees, .89 + wind * .22);
        Loop(night ? Clip.Night : Clip.Day, Bus.World, (night ? .14 : .067) * (1 - Max(marsh, sea)));
        Loop(Clip.Generator, Bus.World, .19 * camp);

        Event(ref _wildlife, dt, sea > .61 ? Clip.Gull : trees > .3 && !night ? Clip.Birds : marsh > .3 ? Clip.Frogs : Clip.Raven,
            night && marsh < .3 ? 0 : .17, 7, 23);
        Event(ref _weather, dt, Clip.Thunder, .38 * storm, 14, 40);
        Event(ref _camp, dt, Clip.Canvas, .26 * camp, 4, 12);
        Event(ref _gust, dt, Clip.Crest, .24 * Max(high * wind, Smooth(2, 9, m.v.Y)), 5, 16);
    }

    private void Event(ref double timer, double dt, Clip clip, double level, double min, double max)
    {
        if (timer == 0) timer = _mix.Between(1, min);
        timer -= dt;
        if (timer > 0) return;
        timer = _mix.Between(min, max);
        if (clip == Clip.Canvas && _mix.Between(0, 1) < .5) clip = Clip.Flag;
        Hit(clip, level * _mix.Between(.56, 1), 1, _mix.Between(-.81, .81), Bus.World);
    }

    private void RaceCues(RideGame game, int index)
    {
        var race = game.@event;
        if (race.run.Count <= index || game.mode != RideGame.Mode.RIDE) return;
        int count = (int)Ceiling(race.countdown);
        var run = race.race.Rider(index);
        if (index == 0 && count != _count && (count > 0 || _count > 0)) game.Cue(Clip.Count, count == 0 ? 1.45f : 1);
        if (run.finished > 0 || race.ended)
        {
            if (!_finished) game.Cue(race.fresh_best ? Clip.Record : Clip.Finish);
            _finished = true;
        }
        else
        {
            if (run.next > _gate) game.Cue(Clip.Gate);
            _finished = false;
        }
        _gate = run.next;
        _count = count;
    }
}
