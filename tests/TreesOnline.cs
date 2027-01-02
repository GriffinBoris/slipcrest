using Godot;
using Slipcrest.Audio;
using Slipcrest.Simulation.Multiplayer;
using Slipcrest.World;
using Report = Godot.Collections.Dictionary;

namespace Slipcrest.Runtime;

// Trees of the island that riders online break, and whether everybody finds, sees and hears the same.
public partial class TreesFixture
{
    private static readonly Timber.Wood[] Woods = [Timber.Pine, Timber.Alder, Timber.Palm, Timber.Thorn, Timber.Dead, Timber.Bush];

    /// <summary>So many of each kind of wood, the nearest ones to a place.</summary>
    private static int[] Stand(Vector2 at, int each)
    {
        var bodies = Groundwork.Solids.Bodies.ToArray();
        float Far(int i) => at.DistanceSquaredTo(new(bodies[i].Pose.Origin.X, bodies[i].Pose.Origin.Z));
        return [.. Woods.SelectMany(wood => Enumerable.Range(0, bodies.Length).Where(i => bodies[i].Wood == wood && !Groundwork.Solids.Left(i)).OrderBy(Far).Take(each))];
    }

    /// <summary>Break a tree as a machine does that goes on at a pace.</summary>
    private static bool Break(Rubble rubble, int tree, Vector3 way, float pace)
    {
        if (!rubble.Stands(tree)) return false;
        ref readonly var body = ref rubble.Solids.Bodies[tree];
        rubble.Fell(tree, way * (pace + 2), (float)body.Wood!.Work(2 * rubble.Solids.Blocks[body.First + body.Count - 1].Radius), pace);
        return true;
    }

    /// <summary>What a rider sees and hears of it. Cracks are the ticks at which a tree broke for them,
    /// and Thuds how many crowns came down.</summary>
    private sealed class Witness
    {
        internal readonly Sand Sand;
        internal readonly Dictionary<int, List<int>> Cracks = [];
        internal readonly int From;
        internal float Off;
        internal int Thuds;
        internal int Crowns => _view.Crowns;
        private readonly Deadfall _view = new();

        internal Witness(Sand sand, Node scene, int from = 0)
        {
            (Sand, From) = (sand, from);
            scene.AddChild(_view);
        }

        internal void Look(int[] stand, int tick)
        {
            _view.Follow(Sand, [], 1f / 60);
            foreach (var sound in _view.Sounds)
            {
                if (sound.Clip is < Clip.Crack0 or > Clip.Snap2)
                {
                    Thuds++;
                    continue;
                }
                float Far(int tree) => Sand.soil.Rubble!.Solids.Bodies[tree].Pose.Origin is var at ? new Vector2(sound.At.X - at.X, sound.At.Z - at.Z).Length() : 0;
                int nearest = stand.MinBy(Far);
                Off = Math.Max(Off, Far(nearest));
                if (!Cracks.TryGetValue(nearest, out var when)) Cracks.Add(nearest, when = []);
                when.Add(tick);
            }
        }

        internal void Close() => _view.Free();
    }

    /// <summary>Four riders in a room break 42 trees and bushes of every kind and push what lies there. Every third
    /// one is hit by two of them, each from its own side, before either can know of the other. One comes late,
    /// and one drops out, rides on alone and comes back. At the end everything grows again.</summary>
    public Report Room(Node scene, double loss, ulong seed)
    {
        const int away = 700, late = 1100, back = 1500, quiet = 2300, end = 3300, settled = 300;
        int[] stand = Stand(new(-1000, -700), 7);
        using var room = new RoomLab(loss, seed, sand => sand.soil.Rubble = new(sand.soil, Groundwork.Solids));
        var rng = room.Rng;
        var at = new Vector3(-1000, 0, -700);
        var witnesses = new List<Witness>();
        void Join(int id, int tick) => witnesses.Add(new(room.Join(id, at).Sand, scene, tick));
        foreach (int id in (int[])[1, 2, 4]) Join(id, 0);
        var lost = room.Seats[2];
        // By tree: when the first one broke it, and who hits it a moment later from where.
        var broke = new Dictionary<int, int>();
        var second = new List<(int Tick, RoomLab.Seat Seat, int Tree, Vector3 Way)>();
        var apart = new Dictionary<int, int>();
        int shared = 0, split = 0, next = 0;
        Vector3 Way() => Vector3.Back.Rotated(Vector3.Up, rng.RandfRange(0, Mathf.Tau));
        for (int t = 0; t < end; t++)
        {
            if (t == late) Join(3, t);
            if (t == away) lost.Drop();
            if (t == back) lost.Return();
            if (t > 240 && t < quiet - 200 && t % 44 == 0 && next < stand.Length)
            {
                int tree = stand[(next * 11) % stand.Length];
                // Nobody rides before the cover has lifted.
                var seat = room.Seats[next % (t < late + RoomRepair.WaitTicks ? 3 : 4)];
                if (Break(seat.Rubble, tree, Way(), next % 4 == 1 ? 1 : 6) && seat.Linked) broke[tree] = t;
                if (next++ % 3 == 0) second.Add((t + (int)(rng.Randi() % 16), room.Seats[next % 3], tree, Way()));
            }
            foreach (var (tick, seat, tree, way) in second)
                if (tick == t && Break(seat.Rubble, tree, way, 6)) shared++;
            // What lies there gets a push now and then.
            foreach (var seat in room.Seats)
                if (t > 400 && t < quiet && rng.Randi() % 90 == 0 && seat.Rubble.Stones.Length > 0)
                {
                    var stone = seat.Rubble.Stones[(int)(rng.Randi() % seat.Rubble.Stones.Length)];
                    stone.Velocity += Way() * rng.RandfRange(.5f, 2.5f);
                    seat.Rubble.Knock(stone, default);
                }
            room.Step();
            if (t % 2 == 0) foreach (var one in witnesses) one.Look(stand, t);
            // For how long a tree stands for one of those who are together and is down for another.
            var together = room.Seats.Where(seat => seat.Linked && (seat.Id != 3 || t > late + settled) && (seat != lost || t < away || t > back + settled)).ToArray();
            foreach (int tree in stand)
            {
                bool first = together[0].Rubble.Stands(tree);
                apart[tree] = together.All(seat => seat.Rubble.Stands(tree) == first) ? 0 : apart.GetValueOrDefault(tree) + 1;
                split = Math.Max(split, apart[tree]);
            }
        }
        var (moved, differ, far, turned) = RoomLab.Compare(room.Seats[0].Rubble, [.. room.Seats.Skip(1).Select(seat => seat.Rubble)]);
        // Who was there when it broke hears it once and soon. Who was not never does.
        int twice = 0, unheard = 0, ghosts = 0, lag = 0;
        foreach (var one in witnesses)
            foreach (int tree in stand)
            {
                int count = one.Cracks.TryGetValue(tree, out var when) ? when.Count : 0;
                bool known = broke.TryGetValue(tree, out int first);
                bool there = known && first >= one.From && (one.Sand != lost.Sand || first < away - 60 || first > back);
                if (count > 1) twice++;
                // One of several bushes in a row is not heard.
                if (there && count == 0 && Groundwork.Solids.Bodies[tree].Wood != Timber.Bush) unheard++;
                if (there && count > 0) lag = Math.Max(lag, when![0] - first);
                if (known && !there && one.Sand != lost.Sand && count > 0 && when![0] > first + 120) ghosts++;
            }
        var report = new Report
        {
            ["trees"] = stand.Length, ["moved"] = moved, ["differ"] = differ, ["apart"] = far, ["turned"] = turned, ["shared"] = shared, ["split"] = split / 120.0, ["twice"] = twice, ["unheard"] = unheard,
            ["ghosts"] = ghosts, ["lag"] = lag / 120.0, ["off"] = witnesses.Max(one => one.Off), ["sums"] = room.Seats.Select(seat => seat.Sand.Stones.Sum).Distinct().Count()
        };
        // A minute later the first one finds that they may grow.
        foreach (var seat in room.Seats)
            for (int i = 0; i < 60 * 120; i++) seat.Rubble.Step((float)Dt);
        int before = witnesses.Sum(one => one.Cracks.Values.Sum(when => when.Count));
        for (int t = 0; t < 500; t++)
        {
            room.Seats[0].Rubble.Grow(_ => false);
            room.Step();
            if (t % 2 == 0) foreach (var one in witnesses) one.Look(stand, end + t);
        }
        report["standing"] = room.Seats.Min(seat => stand.Count(seat.Rubble.Stands));
        report["noise"] = witnesses.Sum(one => one.Cracks.Values.Sum(when => when.Count)) - before;
        (_, report["left"], _, _) = RoomLab.Compare(room.Seats[0].Rubble, [.. room.Seats.Skip(1).Select(seat => seat.Rubble)]);
        foreach (var one in witnesses) one.Close();
        return report;
    }

    /// <summary>Somebody joins one rider who has already brought down so many trees and moved so many stones all over
    /// the island. How many seconds it takes until the newcomer knows all of them, those nearby, and when the cover lifts.</summary>
    public Report Newcomer(int trees, int stones, double loss)
    {
        using var room = new RoomLab(loss, 5, sand => sand.soil.Rubble = new(sand.soil, Groundwork.Solids));
        var rng = room.Rng;
        var bodies = Groundwork.Solids.Bodies.ToArray();
        // One of the woods, where many of them lie.
        var at = bodies[Stand(new(-600, 30), 1)[0]].Pose.Origin;
        var old = room.Join(1, at).Rubble;
        int[] grown = [.. Enumerable.Range(0, bodies.Length).Where(i => bodies[i].Wood != null && !Groundwork.Solids.Left(i))], loose = [.. Enumerable.Range(0, bodies.Length).Where(i => bodies[i].Wood == null)];
        int Any(int[] of) => of[rng.Randi() % of.Length];
        while (old.Stones.Length < trees + stones)
        {
            bool tree = old.Stones.Length < trees;
            var stone = old.Laid(tree ? Any(grown) + 1 : Any(loose));
            if (stone.At != old.Read(stone.Body).At && old.Stones.Length > 0 && !old.Laid(old.Read(stone.Body))) continue;
            stone.At += new Vector3(rng.RandfRange(-2, 2), tree ? -stone.At.Y + Groundwork.Solids.Bodies[stone.Body - 1].Pose.Origin.Y : 0, 3);
            if (tree) stone.Turn = new Basis(Vector3.Right.Rotated(Vector3.Up, rng.RandfRange(0, Mathf.Tau)), Mathf.Pi / 2);
            stone.Turn = StoneCode.Turn(stone.Said = StoneCode.Pack(stone.Turn));
            stone.Bed = old.Depth(stone);
            (stone.News, stone.Told) = (true, 1000);
            old.Put(stone);
        }
        while (room.Seats[0].Sand.Stones.Count < trees + stones) room.Step();
        // All of that was a while ago.
        for (int i = 0; i < 700; i++) room.Step();
        var newcomer = room.Join(2, at);
        var moved = old.Stones.ToArray();
        float Far(in Rubble.Stone stone) => new Vector2(stone.At.X - at.X, stone.At.Z - at.Z).Length();
        int within = moved.Count(stone => Far(stone) < 150), view = moved.Count(stone => Far(stone) < 1000);
        double lifts = -1, close = -1, seen = -1;
        int t = 0;
        for (; t < 120 * 120 && newcomer.Rubble.Stones.Length < moved.Length; t++)
        {
            room.Step();
            if (lifts < 0 && newcomer.Sand.Sync.Enter((RoomSand)newcomer.Sand, t)) lifts = t / 120.0;
            if (t % 12 > 0) continue;
            bool Knows(float reach) => moved.All(stone => Far(stone) >= reach || newcomer.Rubble.Read(stone.Body).At == stone.At);
            if (close < 0 && Knows(150)) close = t / 120.0;
            if (seen < 0 && Knows(1000)) seen = t / 120.0;
        }
        for (int i = 0; i < 240; i++) room.Step();
        var (_, differ, _, _) = RoomLab.Compare(old, newcomer.Rubble);
        return new() { ["moved"] = moved.Length, ["within"] = within, ["view"] = view, ["cover"] = lifts, ["near"] = close, ["seen"] = seen, ["all"] = t / 120.0, ["differ"] = differ };
    }

    /// <summary>What becomes of a tree that falls against a rock, of one that something keeps from lying still, and of
    /// one that gets a push every few seconds: when it came to rest, how steep it stays, when it stands again, and
    /// what was still expected to come down or heard to do so.</summary>
    public Report Restless(Node scene, string how)
    {
        using var sand = new HandlingPatch { soft = .12 };
        sand.reseed(0);
        var solids = new LandmarkSolids();
        Grow(solids, "pine", .3, default);
        if (how == "leans") solids.Add(new LandmarkSolids.Block(new(0, 2, 4), Basis.Identity, new(3, 3, 1), .2f));
        solids.Settle();
        var rubble = sand.soil.Rubble = new(sand.soil, solids);
        var witness = new Witness(sand, scene);
        Break(rubble, 0, Vector3.Back, how == "leans" ? 1 : 6);
        int rests = 0, crowns = 0, pushes = 0, t = 0;
        float steep = 0;
        for (; !rubble.Stands(0) && t < 120 * 120; t++)
        {
            var stone = rubble.Stones[0];
            if (how == "stirs" && stone.Moves) rubble.Put(stone with { Velocity = stone.Velocity + Vector3.Right * (t % 2 * 1.2f - .6f) });
            if (how == "is pushed" && t is > 0 and < 7100 && t % 500 == 0)
            {
                stone.Velocity += Vector3.Right * 2;
                rubble.Knock(stone, default);
                pushes++;
            }
            rubble.Step((float)Dt);
            stone = rubble.Stones[0];
            if (stone.Moves) (rests, steep) = (t + 1, stone.Turn.Y.Y);
            if (t % 2 == 0) witness.Look([0], t);
            if (!stone.Moves && t > rests + 2) crowns = Math.Max(crowns, witness.Crowns);
            rubble.Grow(_ => false);
        }
        witness.Close();
        return new() { ["rests"] = rests / 120.0, ["steep"] = steep, ["stands"] = t / 120.0, ["crowns"] = crowns, ["thuds"] = witness.Thuds, ["pushes"] = pushes };
    }

    private readonly List<Witness> _pair = [];

    /// <summary>The same trees on the lawn for a host and a guest, each with its wood, its thickness and its place.</summary>
    public void Grove(Sand sand, Godot.Collections.Array<Godot.Collections.Array> trees)
    {
        var solids = new LandmarkSolids();
        uint key = 0;
        foreach (var tree in trees)
        {
            var at = Lawn + new Vector2(tree[2].AsSingle(), tree[3].AsSingle());
            Grow(solids, tree[0].AsString(), tree[1].AsDouble(), new(at.X, (float)sand.soil.Height(at.X, at.Y), at.Y), key += 2);
        }
        solids.Settle();
        sand.soil.Rubble = new(sand.soil, solids);
    }

    public Vector2 Lawn => new(-1245.7f, 1980);

    /// <summary>Somebody who looks at the trees from now on.</summary>
    public void Watch(Sand sand, Node scene) => _pair.Add(new(sand, scene));

    public void Look(int tick)
    {
        foreach (var one in _pair) one.Look(Whole(one.Sand), tick);
    }

    private static int[] Whole(Sand sand) => [.. Enumerable.Range(0, sand.soil.Rubble!.Solids.Bodies.Length).Where(i => !sand.soil.Rubble.Solids.Left(i))];

    /// <summary>For each of them how often every tree cracked. Nobody looks any longer.</summary>
    public Godot.Collections.Array<Godot.Collections.Array<int>> Heard()
    {
        Godot.Collections.Array<Godot.Collections.Array<int>> heard = [.. _pair.Select(one => new Godot.Collections.Array<int>(Whole(one.Sand).Select(tree => one.Cracks.TryGetValue(tree, out var when) ? when.Count : 0)))];
        foreach (var one in _pair) one.Close();
        _pair.Clear();
        return heard;
    }

    /// <summary>Bring one of them down.</summary>
    public void Bring(Sand sand, int tree) => Break(sand.soil.Rubble!, 2 * tree, Vector3.Back, 6);

    /// <summary>Let so many seconds pass over what lies there.</summary>
    public void Wait(Sand sand, double seconds)
    {
        for (int i = 0; i < seconds * 120; i++) sand.soil.Rubble!.Step((float)Dt);
    }

    /// <summary>Let every tree grow again that has lain long enough, wherever anybody is.</summary>
    public void Regrow(Sand sand)
    {
        for (int i = sand.soil.Rubble!.Stones.Length; i > 0; i--) sand.soil.Rubble.Grow(_ => false);
    }

    public int Standing(Sand sand) => Whole(sand).Count(sand.soil.Rubble!.Stands);

    /// <summary>How many trees are down for two riders, and how many of them not in the same way.</summary>
    public Report Compare(Sand a, Sand b)
    {
        var (moved, differ, apart, turned) = RoomLab.Compare(a.soil.Rubble!, b.soil.Rubble!);
        return new() { ["moved"] = moved, ["differ"] = differ, ["apart"] = apart, ["turned"] = turned };
    }
}
