using Godot;
using Slipcrest.Audio;
using Slipcrest.Simulation.Terrain;
using Slipcrest.World;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Runtime;

public partial class EngineSound
{
    private double _wildlife, _weather, _camp, _roar, _bolt;
    // The river drops into its pool here.
    private static readonly Vector2 Falls = new(-776, -276.5f);
    private double _blown;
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

    // The loudest white water between the beach and the outer bars, from 0 to 1.
    private static double Breaking(Vector2 point, double seconds)
    {
        var seaward = -Island.Ashore(point.X, point.Y);
        double most = 0;
        for (int i = -1; i < 8; i++)
        {
            var at = point + seaward * (i * 30);
            var shore = Island.Shore(at.X, at.Y);
            if (shore.Inland > 0) continue;
            double white = Sea.At(at.X, at.Y, Island.Height(at.X, at.Y), shore, seconds).Shear / Swell.Rolling;
            most = Max(most, white / (1 + Abs(i) * .4));
        }
        return most;
    }

    private void Ambience(Machine m, double dt)
    {
        var point = new Vector2(m.p.X, m.p.Z);
        // Metres to the waterline, and how much of the swell comes in there.
        var shore = Island.Shore(point.X, point.Y);
        double surf = .35 + .65 * shore.Share;
        double sea = surf * (1 - Smooth(30, 335, Abs(shore.Inland)));
        double beach = surf * (1 - Smooth(4, 96, Abs(shore.Inland)));
        // A wave comes down at once and hisses out slowly.
        double roar = sea > 0 ? Breaking(point, m.sand.soil.SeaClock) : 0;
        _roar += (roar - _roar) * (1 - Exp(-dt * (roar > _roar ? 7 : .7)));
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
        var hot = Geyser.Heard(point, m.sand.soil.SeaClock);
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
        bool night = _game?.desert.Dark > .5f;
        var air = m.sand.air_at(m.p);
        double wind = Smooth(2, 18, air.Length()) * (1 - .64 * trees);
        // The front rumbles across the dunes well before it arrives.
        double storm = Max(m.sand.veil(m.p), .6 * m.sand.soil.Front.Roar(m.p));
        double high = Smooth(30, 130, m.p.Y);
        // Drops patter one by one until they run together into a roar. Nothing sings meanwhile.
        double rain = m.sand.soil.Rainfall(m.p.X, m.p.Z, m.p.Y), pours = Smooth(20, 105, rain), hush = 1 - Smooth(.5, 9, rain);
        Loop(Clip.Rain, Bus.World, .30 * Smooth(.2, 16, rain) * (1 - .75 * pours));
        Loop(Clip.Downpour, Bus.World, .42 * pours);
        // One low breath that comes and goes with the gusts. The gale grows out of it.
        Loop(Clip.Breeze, Bus.World, (.24 + .08 * high) * Sqrt(Min(1, air.Length() / 8)), .88 + wind * .24);
        Loop(Clip.Gale, Bus.World, .32 * Max(storm, wind));
        Loop(Clip.Surf, Bus.World, .3 * beach + .6 * _roar * Min(1, 4 * sea), 1 - .2 * _roar, Bearing(-Island.Ashore(point.X, point.Y), .35));
        Loop(Clip.Ocean, Bus.World, .28 * sea * (1 - .7 * beach), .93, -.23);
        Loop(Clip.Creek, Bus.World, .31 * creek, 1, -.32);
        Loop(Clip.Geyser, Bus.World, .8 * hot.Roar, .8 + .2 * hot.Roar, Bearing(hot.Way, 0));
        Loop(Clip.Boil, Bus.World, .3 * hot.Boil, .75);
        Loop(Clip.Falls, Bus.World, (m.sand.soil.Under(m.p.X, m.p.Z, m.p.Y) ? .35 : .6) * Near(point, Falls, 280), 1, Bearing(Falls - point, 0));
        Loop(Clip.Marsh, Bus.World, .12 * marsh * hush, .98, .23);
        Loop(Clip.Leaves, Bus.World, .15 * trees, .89 + wind * .22);
        // The insects of the day sit in the grass and the trees. Over bare sand they are only a hiss.
        double growth = Max(trees, Island.Share(point.X, point.Y, Soil.Turf) + Island.Share(point.X, point.Y, Soil.Litter));
        Loop(night ? Clip.Night : Clip.Day, Bus.World, (night ? .14 : .067 * growth) * (1 - Max(marsh, sea)) * hush);
        Loop(Clip.Generator, Bus.World, .19 * camp);

        Event(ref _wildlife, dt, sea > .61 ? Clip.Gull : trees > .3 && !night ? Clip.Birds : marsh > .3 ? Clip.Frogs : Clip.Raven,
            night && marsh < .3 ? 0 : .17 * hush, 7, 23);
        Event(ref _weather, dt, Clip.Thunder, .38 * storm, 14, 40);
        // Thunder takes its time to come over, and only its low part comes far.
        var bolt = m.sand.soil.Weather.Struck;
        double away = new Vector2((float)bolt.X, (float)bolt.Z).DistanceTo(point), since = m.sand.soil.SeaClock - bolt.Time - away / 340;
        if (since >= 0 && bolt.Time != _bolt)
        {
            if (since < 1) Hit(Clip.Thunder, .62 * (1 - .8 * Smooth(300, 6500, away)), 1.12 - .32 * Smooth(0, 4000, away), .5 * Bearing(new((float)bolt.X - point.X, (float)bolt.Z - point.Y), 0), Bus.World);
            _bolt = bolt.Time;
        }
        Event(ref _camp, dt, Clip.Canvas, .26 * camp, 4, 12);
        // The blowhole blasts once with every wave, and that takes its time to come over.
        double far = point.DistanceTo(Landmarks.Blowhole);
        var (wave, age, force) = Landmarks.Blast(m.sand.soil.SeaClock - far / 340);
        if (wave != _blown && age < .3)
            Hit(Clip.Spout, .7 * force * Near(point, Landmarks.Blowhole, 380), 1.12 - .24 * force, Bearing(Landmarks.Blowhole - point, 0), Bus.World);
        _blown = wave;
    }

    // Trees that break and come down, no matter who rode into them.
    private void Timber(List<Deadfall.Sound> sounds, Vector3 ear)
    {
        foreach (var sound in sounds)
            Hit(sound.Clip, sound.Gain * Min(1, 10 / ear.DistanceTo(sound.At)), sound.Rate, Bearing(new Vector2(sound.At.X - ear.X, sound.At.Z - ear.Z), 0),
                sound.Clip >= Clip.Crown0 ? Bus.World : Bus.Body, sound.From);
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
