using System.Runtime.InteropServices;
using Godot;
using Slipcrest.Simulation.Multiplayer;
using Slipcrest.Simulation.Terrain;
using static System.MathF;

namespace Slipcrest.World;

/// <summary>Stones and wood that were knocked about in this ride: where each of them is, and
/// how it flies, rolls and comes to rest. Whatever is not listed here lies where the island
/// was laid out.</summary>
internal sealed partial class Rubble(SandSimulation sand, LandmarkSolids solids)
{
    /// <summary>A body that no longer is where it was laid. Bed is how deep it still stands in
    /// the ground. News is something that other riders have not heard yet, and Told for how
    /// many ticks of its way. Since is the tick at which it left the place where it was laid out,
    /// and Alone for how many seconds nobody has pushed it. Said is the turn of one that lies,
    /// as a packet has it.</summary>
    internal struct Stone
    {
        internal int Body, Still, Told, Since;
        internal uint Said;
        internal Vector3 At, Velocity, Spin;
        internal Basis Turn;
        internal float Bed, Alone;
        internal bool News;

        internal bool Moves { readonly get => Still < Calm; set => Still = value ? 0 : Calm; }
    }

    // A stone that has been slow for so many ticks lies.
    private const int Calm = 15;
    private const int Corners = 18;
    private const int Most = 64;
    // The slowest speed that moves one that lies, and the fastest that it turns.
    private const float Least = .05f, Whirl = 40;
    private const float Gravity = 9.81f;
    // Friction of stone and wood on the ground, and how much branches add to it that dig in.
    private const float Drag = .6f, Grip = 1.6f;
    // What the ground before a stone weighs on it, in newtons for each metre of its width
    // and each square metre of its depth. Packed earth three times as much as it rests with.
    private const float Earth = 24000;
    // For so many ticks a tree is down at least before it grows again.
    private const int Fallow = 60 * 120;
    // So many seconds a tree takes to come down. After that it counts as slow at a speed that
    // rises by Tires each second, so that none that leans on something stirs for ever.
    private const float Falling = 6, Tires = .25f;

    private readonly bool[] _gone = new bool[solids.Bodies.Length];
    // By the body that was laid out there.
    private readonly Dictionary<int, int> _slots = [];
    private readonly List<Stone> _stones = [];
    private readonly List<int> _moving = [];
    private readonly Dictionary<(int, int), List<int>> _squares = [];
    private int _ticks, _next;

    internal LandmarkSolids Solids => solids;
    /// <summary>Everything that was moved, the first one first.</summary>
    internal ReadOnlySpan<Stone> Stones => CollectionsMarshal.AsSpan(_stones);
    internal int Moving => _moving.Count;
    /// <summary>Goes up whenever a stone was set down somewhere else.</summary>
    internal int Changes { get; private set; }

    /// <summary>List the solids that may be within so many metres, each where it is now.</summary>
    internal int Around(Vector3 at, float reach, Span<LandmarkSolids.Block> found)
    {
        int count = solids.Around(at, reach, _gone, found);
        if (_stones.Count == 0) return count;
        if (_squares.TryGetValue((LandmarkSolids.Square(at.X), LandmarkSolids.Square(at.Z)), out var near))
            foreach (int i in near) count = List(Stones[i], at, reach, found, count);
        foreach (int i in _moving) count = List(Stones[i], at, reach, found, count);
        return count;
    }

    private int List(in Stone stone, Vector3 at, float reach, Span<LandmarkSolids.Block> found, int count)
    {
        var body = solids.Bodies[stone.Body];
        for (int k = 0; k < body.Count && count < found.Length; k++)
        {
            var block = Now(stone, body, k);
            float far = block.Reach + reach;
            if (block.Radius > Timber.Twig && at.DistanceSquaredTo(block.At) < far * far) found[count++] = block;
        }
        return count;
    }

    /// <summary>How far a ball gets on a straight way, as a share of it.</summary>
    internal float Sight(Vector3 from, Vector3 to, float radius)
    {
        float free = solids.Sight(from, to, radius, _gone);
        if (_stones.Count == 0) return free;
        int steps = LandmarkSolids.Steps(from, to, radius);
        for (int step = 0; step <= steps; step++)
        {
            var at = from.Lerp(to, (float)step / steps);
            if (!_squares.TryGetValue((LandmarkSolids.Square(at.X), LandmarkSolids.Square(at.Z)), out var near)) continue;
            foreach (int i in near)
            {
                var body = solids.Bodies[Stones[i].Body];
                for (int k = 0; k < body.Count; k++) free = Min(free, Now(Stones[i], body, k).Sight(from, to, radius));
            }
        }
        return free;
    }

    // One of its solids as the stone lies now.
    private LandmarkSolids.Block Now(in Stone stone, in LandmarkSolids.Body body, int k)
    {
        var block = solids.Blocks[body.First + k];
        return block with { At = stone.At + stone.Turn * ((block.At - body.Pose.Origin) * body.Pose.Basis), Turn = stone.Turn * (body.Pose.Basis.Transposed() * block.Turn) };
    }

    /// <summary>A body as it is now, or what is left of it.</summary>
    internal Stone Read(int body) => _slots.TryGetValue(solids.Root(body), out int slot) ? _stones[slot] : Laid(body);

    /// <summary>A body as it was laid out.</summary>
    internal Stone Laid(int body)
    {
        var pose = solids.Bodies[body].Pose;
        var stone = new Stone { Body = body, At = pose.Origin, Turn = pose.Basis, Moves = false };
        stone.Bed = Depth(stone);
        return stone;
    }

    /// <summary>How deep its lowest corner is in the ground.</summary>
    internal float Depth(in Stone stone)
    {
        Span<Foot> feet = stackalloc Foot[Corners];
        Feet(stone, 0, 0, feet, out float depth);
        return depth;
    }

    internal bool Moves(int body) => _gone[solids.Root(body)] && _stones[_slots[solids.Root(body)]].Moves;
    /// <summary>Whether this is a tree that stands where it grew.</summary>
    internal bool Stands(int body) => solids.Bodies[body].Wood != null && !_gone[solids.Root(body)];
    /// <summary>The same by its name. What has no body stands for good.</summary>
    internal static bool Stands(Rubble? rubble, uint key) => rubble == null || rubble._stones.Count == 0 || !rubble.Solids.Find(key, out int body) || rubble.Stands(body);
    /// <summary>Whether it lies exactly where it was laid out. A tree that was set down there has
    /// taken root again.</summary>
    internal bool Laid(in Stone stone) => !stone.Moves && stone.At == solids.Bodies[stone.Body].Pose.Origin && !solids.Left(stone.Body);
    private bool Grows(in Stone stone) => solids.Bodies[stone.Body].Wood != null && Laid(stone);

    /// <summary>A machine has pushed it, while its weight had already made it faster by a fall.
    /// What hardly moved stays where it is.</summary>
    internal void Knock(Stone stone, Vector3 fall)
    {
        bool stirs = Pace(stone, solids.Bodies[stone.Body]) > Least, moves = Moves(stone.Body);
        // More than these never fly at once. What comes on top waits for its turn.
        if (!moves && (!stirs || _moving.Count >= Most)) return;
        stone.Velocity -= fall;
        stone.Spin = stone.Spin.LimitLength(Whirl);
        if (stirs) (stone.Still, stone.Alone, stone.News) = (0, 0, true);
        // A blow takes a few ticks. Nobody has to hear of its beginning.
        if (!moves) stone.Told = Every / 2;
        Guess(stone.Body);
        Put(stone);
    }

    /// <summary>A blow has broken a tree, and whatever gave it pushes on at a pace. Either the foot
    /// of the trunk bursts and what stood above it comes down, or it goes over with its roots
    /// still in the ground. The work that its wood took is what throws it over. Yet a rod that
    /// is pushed at its end goes on a quarter as fast.</summary>
    internal void Fell(int tree, Vector3 blow, float work, float pace)
    {
        ref readonly var whole = ref solids.Bodies[tree];
        var stone = Laid(pace > whole.Wood!.Gives ? tree + 1 : tree);
        ref readonly var body = ref solids.Bodies[stone.Body];
        // It turns about its foot.
        var root = solids.Blocks[whole.First + whole.Count - 1];
        float high = stone.At.DistanceTo(root.At) + root.Half.Y + root.Radius;
        var way = blow.Normalized() * Min(Whirl, Min(blow.Length() / 4, Sqrt(2 * work / (body.Build.X / (high * high) + body.Mass))) / high);
        (stone.Velocity, stone.Spin) = (way * high, Vector3.Up.Cross(way));
        (stone.Still, stone.News, stone.Told) = (0, true, Every);
        Guess(tree);
        Put(stone);
    }

    /// <summary>Set a stone down, or let it go on its way from there.</summary>
    internal void Put(Stone stone)
    {
        int root = solids.Root(stone.Body);
        _gone[root] = !Grows(stone);
        stone.Since = _ticks;
        if (!_slots.TryGetValue(root, out int slot))
        {
            _slots.Add(root, slot = _stones.Count);
            _stones.Add(stone);
            Join(slot);
            return;
        }
        ref var old = ref CollectionsMarshal.AsSpan(_stones)[slot];
        // Whoever pushes a tree that is down does not keep it from growing again.
        if (!Grows(old)) stone.Since = old.Since;
        if (old.Moves && stone.Moves)
        {
            old = stone;
            return;
        }
        if (old.Moves) _moving.Remove(slot);
        else Sort(slot, false);
        old = stone;
        Join(slot);
    }

    private void Join(int slot)
    {
        Changes++;
        if (Stones[slot].Moves) _moving.Add(slot);
        else Sort(slot, true);
    }

    /// <summary>Look at the next of them. A tree that broke a minute ago stands again,
    /// unless somebody might see how it turns up or how what lies there goes.</summary>
    internal void Grow(Func<Vector3, bool> seen)
    {
        if (_stones.Count == 0) return;
        _next = (_next + 1) % _stones.Count;
        ref readonly var stone = ref Stones[_next];
        int root = solids.Root(stone.Body);
        if (stone.Moves || !_gone[root] || _ticks - stone.Since < Fallow || solids.Bodies[root].Wood == null) return;
        if (!seen(stone.At) && !seen(solids.Bodies[root].Pose.Origin)) Put(Laid(root) with { News = true, Told = Every });
    }

    // Put it into the squares that it may be met from, or take it out.
    private void Sort(int slot, bool there)
    {
        if (Grows(Stones[slot])) return;
        var body = solids.Bodies[Stones[slot].Body];
        var (low, high) = (Vector3.Inf, -Vector3.Inf);
        for (int k = 0; k < body.Count; k++)
        {
            var block = Now(Stones[slot], body, k);
            var wide = Vector3.One * (block.Reach + LandmarkSolids.Margin);
            (low, high) = (low.Min(block.At - wide), high.Max(block.At + wide));
        }
        for (int z = LandmarkSolids.Square(low.Z); z <= LandmarkSolids.Square(high.Z); z++)
            for (int x = LandmarkSolids.Square(low.X); x <= LandmarkSolids.Square(high.X); x++)
            {
                if (!_squares.TryGetValue((x, z), out var list)) _squares.Add((x, z), list = []);
                if (there) list.Add(slot);
                else list.Remove(slot);
            }
    }

    internal void Step(float dt)
    {
        for (int i = _moving.Count - 1; i >= 0; i--) Go(_moving[i], dt);
        _ticks++;
        while (_film.TryPeek(out var old) && old.Tick < _ticks - Reel) _film.Dequeue();
    }

    private void Go(int slot, float dt)
    {
        ref var stone = ref CollectionsMarshal.AsSpan(_stones)[slot];
        Remember(stone);
        Move(ref stone, dt);
        stone.Told++;
        if (stone.Moves) return;
        Rest(ref stone);
        _moving.Remove(slot);
        Join(slot);
    }

    // It lies as a packet can say it, so that it lies like that for everybody.
    private void Rest(ref Stone stone)
    {
        stone.Velocity = stone.Spin = default;
        stone.Turn = StoneCode.Turn(stone.Said = StoneCode.Pack(stone.Turn));
        stone.Bed = Depth(stone);
        (stone.News, stone.Told) = (true, Every);
    }

    // So many ticks pass before others hear again of a stone that is still being pushed.
    private const int Every = 12;

    /// <summary>The next stone from a place in the list on that others have to hear of.</summary>
    internal int News(int from)
    {
        while (from < _stones.Count && !(Stones[from].News && Stones[from].Told >= Every)) from++;
        return from < _stones.Count ? from : -1;
    }

    /// <summary>A stone that others now hear of.</summary>
    internal Stone Tell(int slot)
    {
        ref var stone = ref CollectionsMarshal.AsSpan(_stones)[slot];
        (stone.News, stone.Told) = (false, 0);
        return stone;
    }

    /// <summary>A corner on the ground or on something solid. Out points away from that, Room
    /// is how far it still is and Hold what the earth there holds it with, in newtons. Borne
    /// and Slid are what it has pushed with so far, in newton seconds.</summary>
    internal struct Foot
    {
        internal Vector3 Arm, Out, Slid;
        internal float Room, Bounce, Ease, Hold, Borne;
    }

    /// <summary>List every corner that is on the ground or may come down on it within a step.
    /// Depth is how far the lowest of them is in it.</summary>
    internal int Feet(in Stone stone, float dt, float bounce, Span<Foot> feet, out float depth)
    {
        ref readonly var body = ref solids.Bodies[stone.Body];
        double y = stone.At.Y + .5f;
        float level = (float)sand.Height(stone.At.X, stone.At.Z, y), deep = 0;
        var n = sand.Support(stone.At.X, stone.At.Z, y);
        int count = 0;
        depth = 0;
        for (int k = 0; k < body.Count; k++)
        {
            var block = Now(stone, body, k);
            if (block.At.Y > level + 3 * block.Reach + 1) continue;
            for (int corner = 0; corner < 8 && count < feet.Length; corner++)
            {
                // A rod has two corners and a ball has one.
                if ((corner & 1) != 0 && block.Half.X == 0 || (corner & 2) != 0 && block.Half.Y == 0 || (corner & 4) != 0 && block.Half.Z == 0) continue;
                var at = block.Half * new Vector3((corner & 1) * 2 - 1, (corner & 2) - 1, (corner & 4) / 2 - 1);
                var arm = block.At + block.Turn * at - n * block.Radius - stone.At;
                var p = stone.At + arm;
                float room = block.Reach > .6f ? (p.Y - (float)sand.Height(p.X, p.Z, y)) * n.Y : arm.Dot(n) + (stone.At.Y - level) * n.Y;
                // A trunk presses itself into the ground until so much of it is left to ride over.
                if (body.Wood != null) room += Max(0, 2 * block.Radius - Timber.Lying);
                float speed = (stone.Velocity + stone.Spin.Cross(arm)).Dot(n), under = Max(0, -room);
                if (room + Min(0, speed) * dt > .03f) continue;
                (deep, depth) = (deep + under, Max(depth, under));
                // The earth bears whatever stands in it, and does not push it out.
                feet[count++] = new() { Arm = arm, Out = n, Room = Max(room, Min(0, room + stone.Bed)), Bounce = speed < -.8f ? -bounce * speed : 0, Ease = Ease(stone, body, arm, n), Hold = under };
            }
        }
        float hold = deep > 0 ? Earth * stone.Bed * stone.Bed * body.Wide / deep : 0;
        for (int k = 0; k < count; k++) feet[k].Hold *= hold;
        return count;
    }

    /// <summary>Where a body goes within a tick.</summary>
    internal void Move(ref Stone stone, float dt)
    {
        ref readonly var body = ref solids.Bodies[stone.Body];
        double x = stone.At.X, z = stone.At.Z, y = stone.At.Y + .5f;
        float loose = sand.Under(x, z, y) ? 0 : sand.Layers(x, z, sand.Offset(x, z)).X;
        stone.Velocity.Y -= Gravity * dt;
        // Water slows a stone down and carries part of it.
        if (sand.WaterLevel(x, z) > stone.At.Y) stone.Velocity = stone.Velocity * Exp(-3 * dt) + Vector3.Up * (.4f * Gravity * dt);
        Span<Foot> feet = stackalloc Foot[Corners + 6];
        int count = Feet(stone, dt, (body.Wood != null ? .08f : .32f) * (1 - loose), feet[..Corners], out float depth), ground = count;
        Meet(stone, body, dt, feet, ref count);
        for (int pass = 0; pass < 4; pass++)
            for (int k = 0; k < count; k++) Press(ref stone, body, ref feet[k], dt);
        bool touches = false;
        for (int k = 0; k < ground; k++) touches |= feet[k].Borne > 0;
        // Whatever has lifted it out of its hole, it does not sink back.
        stone.Bed = Min(stone.Bed, depth);
        if (touches && body.Wood != null)
        {
            // Branches keep a tree from rolling, but nothing keeps it from going over.
            stone.Spin = stone.Spin.Slide(stone.Turn.Y);
            stone.Velocity *= Exp(-.2f * dt);
        }
        else if (touches)
        {
            // Loose sand gives way under a stone that rolls, and no edge is sharp enough to roll on.
            stone.Spin *= Exp(-(1.5f + 9 * loose) * dt);
            stone.Velocity *= Exp(-(.2f + 1.5f * loose) * dt);
        }
        stone.At += stone.Velocity * dt;
        float turned = stone.Spin.Length() * dt;
        if (turned > 1e-5f) stone.Turn = (new Basis(stone.Spin.Normalized(), turned) * stone.Turn).Orthonormalized();
        stone.Alone += dt;
        float slow = .22f + (body.Wood != null ? Tires * Max(0, stone.Alone - Falling) : 0);
        stone.Still = count > 0 && Pace(stone, body) < slow ? stone.Still + 1 : 0;
    }

    // How fast the quickest part of it goes at most.
    private static float Pace(in Stone stone, in LandmarkSolids.Body body) => stone.Velocity.Length() + stone.Spin.Length() * body.Wide * .5f;

    // What one newton second there makes of its speed in that direction.
    private static float Ease(in Stone stone, in LandmarkSolids.Body body, Vector3 arm, Vector3 way)
    {
        var turn = arm.Cross(way) * stone.Turn;
        return 1 / body.Mass + turn.Dot(turn / body.Build);
    }

    // Whatever stands in the way stops it as if it were a wall.
    private void Meet(in Stone stone, in LandmarkSolids.Body body, float dt, Span<Foot> feet, ref int count)
    {
        Span<LandmarkSolids.Block> near = stackalloc LandmarkSolids.Block[12];
        int found = Around(stone.At, body.Wide * .5f + stone.Velocity.Length() * dt, near);
        var own = Now(stone, body, 0);
        for (int i = 0; i < found && count < feet.Length; i++)
        {
            // Nothing but leaves and twigs of two trees meet.
            if (near[i].Loose == stone.Body || body.Wood != null && near[i].Loose >= 0 && solids.Bodies[near[i].Loose].Wood != null) continue;
            // Stones of one heap lie in each other. They may part, but go no deeper.
            float room = Max(0, -near[i].Meet(own, out var out_, out var point));
            var arm = point - stone.At;
            float speed = (stone.Velocity + stone.Spin.Cross(arm)).Dot(out_);
            if (room + speed * dt < 0) feet[count++] = new() { Arm = arm, Out = out_, Room = room, Bounce = speed < -.8f ? -.25f * speed : 0, Ease = Ease(stone, body, arm, out_) };
        }
    }

    /// <summary>Let a corner take what it has to bear, and as much of a push along the ground
    /// as friction and earth allow.</summary>
    internal static void Press(ref Stone stone, in LandmarkSolids.Body body, ref Foot foot, float dt)
    {
        static void Push(ref Stone stone, in LandmarkSolids.Body body, Vector3 arm, Vector3 push)
        {
            stone.Velocity += push / body.Mass;
            stone.Spin += stone.Turn * ((arm.Cross(push) * stone.Turn) / body.Build);
        }
        var motion = stone.Velocity + stone.Spin.Cross(foot.Arm);
        float aim = Max(foot.Bounce, foot.Room > 0 ? -foot.Room / dt : Min(-.2f * foot.Room / dt, .8f));
        float borne = Max(0, foot.Borne + (aim - motion.Dot(foot.Out)) / foot.Ease);
        Push(ref stone, body, foot.Arm, foot.Out * (borne - foot.Borne));
        foot.Borne = borne;
        var slide = (stone.Velocity + stone.Spin.Cross(foot.Arm)).Slide(foot.Out);
        float speed = slide.Length();
        if (speed < 1e-4f) return;
        var slid = (foot.Slid - slide / Ease(stone, body, foot.Arm, slide / speed)).LimitLength((Drag + Grip * (body.Wood?.Crown ?? 0)) * borne + foot.Hold * dt);
        Push(ref stone, body, foot.Arm, slid - foot.Slid);
        foot.Slid = slid;
    }
}
