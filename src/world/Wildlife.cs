#nullable disable
using Godot;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

public partial class Wildlife : RefCounted
{
    // Small grazing groups and coveys. This motion is local decoration. It
    // never moves a machine, edits the ground or consumes the physics RNG.
    public Vector2 home;
    public Vector2 flee = Vector2.Zero;
    public GArray dodge = new GArray { Vector2.Zero, Vector2.Zero, Vector2.Zero, Vector2.Zero, Vector2.Zero };
    public double previous = -1.0;
    public double alarm = -100.0;
    public int seed_id;
    public bool herd;
    public bool flock;

    public Wildlife() { }
    public Wildlife(DesertSite site)
    {
        seed_id = site.seed_id;
        herd = site.wildlife == 2;
        flock = site.wildlife == 1;
        home = site.center + Vector2.FromAngle((float)site.yaw) * 18.0f;
        if (site.key.Y == -1000000)
        {
            home = Places.All[site.key.X].At + new Vector2((float)(site.key.X % 2 == 0 ? -6.0 : 6.0), 19.0f);
            flock = true;
        }
    }

    public bool react(double time, GArray riders)
    {
        if (time - alarm < 23.0)
        {
            return false;
        }
        double best = double.PositiveInfinity;
        foreach (Variant mValue in riders)
        {
            Machine m = mValue.As<Machine>();
            Vector2 offset = home - new Vector2(m.p.X, m.p.Z);
            double speed = new Vector2(m.v.X, m.v.Z).Length();
            float d = offset.Length();
            if (d < best && d < Math.Min(43.0, 10.0 + speed * 2.7))
            {
                best = d;
                // Peel away from the track instead of running ahead of a bike.
                double side = Math.Abs(offset.X) > .1 ? Math.Sign(offset.X) : 1.0;
                flee = (offset.Normalized() + new Vector2((float)(side * .92), 0.0f)).Normalized();
            }
        }
        if (best == double.PositiveInfinity)
        {
            return false;
        }
        alarm = time;
        return true;
    }

    public Vector2 sidestep(int i, Vector2 pos, GArray riders, double dt)
    {
        // Split the herd around a projected line when a driver catches it.
        double best = 6.0;
        Vector2 move = Vector2.Zero;
        foreach (Variant mValue in riders)
        {
            Machine m = mValue.As<Machine>();
            Vector2 delta = pos - new Vector2(m.p.X, m.p.Z);
            Vector2 speed = new Vector2(m.v.X, m.v.Z);
            if (speed.LengthSquared() < 5.0 || delta.LengthSquared() > 36.0 * 36.0)
            {
                continue;
            }
            double lead = Math.Clamp(delta.Dot(speed) / speed.LengthSquared(), 0.0, .53);
            float gap = (delta - speed * (float)lead).Length();
            if (gap < best)
            {
                best = gap;
                Vector2 side = speed.Normalized().Orthogonal();
                move = side * (float)(delta.Dot(side) > 0.0 ? 1.0 : -1.0) * (float)(6.0 - gap);
            }
        }
        dodge[i] = dodge[i].AsVector2().MoveToward(move, (float)(dt * (best < 6.0 ? 8.0 : 1.3)));
        return dodge[i].AsVector2();
    }

    public void animate(LivingDesert view, Sand terrain, double distance, GArray riders)
    {
        double now = terrain.clock;
        double dt = Math.Clamp(now - previous, 0.0, .1);
        previous = now;
        double phase = seed_id % 641 * .31;
        if (herd && distance < 160.0 * 160.0)
        {
            for (int i = 0; i < 3 + Mathf.PosMod(seed_id, 3); i++)
            {
                double age = now - alarm - .13 * i;
                Vector2 offset = new Vector2((float)(-2.4 * i + .86 * (i % 2) + 2.1), (float)(1.69 * (i % 3) + .53 * i));
                Vector2 d = flee.Rotated((float)(.10 * (i - 1.5)));
                double run = Math.Clamp((age - .26) / 6.0, 0.0, 1.0);
                double back = Mathf.SmoothStep(9.0, 22.0, age);
                double excursion = (1.0 - Math.Pow(1.0 - run, 1.65)) * (1.0 - back);
                Vector2 pos = home + offset + d * (float)excursion * 44.0f;
                pos += sidestep(i, pos, riders, dt);
                double strength = Mathf.SmoothStep(.07, .52, age) * (1.0 - Mathf.SmoothStep(3.0, 6.6, age));
                double travel = strength + .48 * Math.Sin(Math.PI * back);
                double turn = Mathf.SmoothStep(-.03, .53, age) * (1.0 - Mathf.SmoothStep(20.0, 22.0, age));
                double face = 1.51 + .65 * Math.Sin(i * 2.9 + phase);
                double yaw = Mathf.LerpAngle(face, Math.Atan2(d.X, d.Y), turn);
                yaw += Math.PI * Mathf.SmoothStep(8.6, 10.0, age) * (1.0 - Mathf.SmoothStep(20.0, 22.0, age));
                double watch = Mathf.SmoothStep(-.2, .06, age) * (1.0 - Mathf.SmoothStep(19.0, 22.0, age));
                double stride = now * 8.0 + 9.0 * Math.Min(7.0, Math.Max(age, 0.0)) + phase + 2.17 * i;
                oryx(view, terrain, pos, yaw, stride, travel, watch, now + phase + 2.67 * i);
            }
        }
        if (flock && distance < 205.0 * 205.0)
        {
            _stood ??= Enumerable.Range(0, 12).Select(i => (Post(i, phase) + Stroll(i, now - alarm).At, Stroll(i, now - alarm).Face)).ToArray();
            for (int i = 0; i < 7 + Mathf.PosMod(seed_id, 5); i++)
            {
                double wait = .054 * ((i * 5) % 11), age = now - alarm - wait;
                Vector2 post = Post(i, phase);
                if (age is < 0.0 or > Flight)
                {
                    // Keep feeding from the clock that ran before the alarm.
                    double calm = age < 0.0 ? now - _calm : now - alarm;
                    var (at, face, hop, peck) = Stroll(i, calm);
                    if (age > Flight) _calm = alarm;
                    _stood[i] = (post + at, face);
                    Perch(view, terrain, post + at, face, hop, age < 0.0 && now - alarm < 1.0 ? -.12 : peck);
                    continue;
                }
                double lift = Mathf.SmoothStep(0.0, 4.6, age) * (1.0 - Mathf.SmoothStep(15.0, Flight, age));
                double arc = age * (.343 + .021 * i);
                var (landing, facing, _, _) = Stroll(i, Flight + wait);
                Vector2 origin = _stood[i].At.Lerp(post + landing, (float)Mathf.SmoothStep(6.0, 15.0, age));
                Vector2 dir = flee.Rotated((float)(-1.6 + .25 * i));
                double span = (20.0 + .38 * i) * (1.0 - Mathf.SmoothStep(14.0, Flight, age));
                Vector2 pt = origin + dir.Rotated((float)(arc * .5)) * (float)(2.0 * span * Math.Sin(arc * .5));
                double altitude = lift * (12.0 + i * .81) + 2.8 * Mathf.SmoothStep(0.0, 1.1, age) * (1.0 - Mathf.SmoothStep(1.0, 4.0, age));
                double heading = Mathf.LerpAngle(_stood[i].Face, Math.Atan2(dir.X, dir.Y) - arc, Mathf.SmoothStep(0.0, .35, age));
                heading = Mathf.LerpAngle(heading, facing, Mathf.SmoothStep(Flight - .8, Flight, age));
                // Leap with the body steep, level out, then flare to land.
                double steep = .62 * (1.0 - Mathf.SmoothStep(.1, 1.0, age)) + .72 * Mathf.SmoothStep(Flight - 1.6, Flight - .3, age);
                double fold = 1.0 - Mathf.SmoothStep(0.0, .16, age) * (1.0 - Mathf.SmoothStep(Flight - .16, Flight, age));
                Fly(view, terrain, pt, altitude, heading, now * 19.0 + phase + i * 3.33, 1.0, 1.1, steep, fold);
            }
        }
        // A pair of soaring birds use the warm rising air over each colony.
        for (int i = 0; i < 2; i++)
        {
            double angle = phase + now * (.21 + .03 * i) + .87 * i;
            Vector2 pos = home + Vector2.FromAngle((float)angle) * (float)(34.0 + 12.0 * i);
            Fly(view, terrain, pos, 26.0 + 4.0 * i + 2.0 * Math.Sin(angle * 2.0), -angle, now * 9.0 + phase + i, .14, 1.63, 0.0, 0.0);
        }
    }

    private const double Flight = 21.0;
    // Where each bird last stood, and when its present round of feeding began.
    private (Vector2 At, double Face)[] _stood;
    private double _calm = -100.0;

    private Vector2 Post(int i, double phase) =>
        home + new Vector2(8.0f, 4.0f) + Vector2.FromAngle((float)(i * 2.4 + phase)) * (float)Math.Sqrt(i) * 1.54f;

    // Feed for a few seconds, then hop to another spot close by.
    private static (Vector2 At, double Face, double Hop, double Peck) Stroll(int i, double t)
    {
        double period = 4.1 + .83 * (i * 7 % 5), stage = t / period + .37 * i;
        int n = Mathf.FloorToInt(stage);
        Vector2 Spot(int k) => Vector2.FromAngle(2.4f * k + 1.7f * i) * (.35f + .55f * Mathf.PosMod(.618f * k + .31f * i, 1));
        Vector2 last = Spot(n - 1), here = Spot(n), next = Spot(n + 1);
        double left = (stage - n - 1.0) * period + .85, go = Math.Clamp(left / .85, 0.0, 1.0);
        double face = Mathf.LerpAngle(Math.Atan2(here.X - last.X, here.Y - last.Y), Math.Atan2(next.X - here.X, next.Y - here.Y), Mathf.SmoothStep(-.35, .05, left));
        double feed = Mathf.SmoothStep(-.1, .3, Math.Sin(t * .9 + 2.1 * i)) * (1.0 - Mathf.SmoothStep(-.4, -.1, left));
        double peck = 1.02 * feed * Mathf.SmoothStep(.1, .75, Math.Sin(t * 4.6 + 1.9 * i));
        return (here.Lerp(next, (float)go), face, .055 * Math.Abs(Math.Sin(go * Math.PI * 3.0)), peck);
    }

    private static float Ground(Sand terrain, Vector2 p) => (float)(terrain.@base(p.X, p.Y) + terrain.sheet(p.X, p.Y).X);

    private static void Perch(LivingDesert view, Sand terrain, Vector2 p, double yaw, double hop, double tip)
    {
        const float size = 1.1f;
        Basis frame = new Basis(Vector3.Up, (float)yaw).Scaled(Vector3.One * size);
        var foot = new Vector3(p.X, Ground(terrain, p) + (float)hop, p.Y);
        view.put("legs", new Transform3D(frame, foot));
        view.put("perch", new Transform3D(frame * new Basis(Vector3.Right, (float)tip), foot + Vector3.Up * DesertFauna.Hip * size));
    }

    // The arm swings from the shoulder and the hand follows it late.
    private static void Fly(LivingDesert view, Sand terrain, Vector2 p, double height, double yaw, double beat, double strength, double size, double steep, double fold)
    {
        double glide = Mathf.SmoothStep(4.0, 11.0, height);
        double power = strength * (1.0 - glide * Mathf.SmoothStep(-.6, .41, Math.Sin(beat * .085)));
        Basis frame = new Basis(Vector3.Up, (float)yaw) * new Basis(Vector3.Back, (float)(.23 * glide)) * new Basis(Vector3.Right, (float)-steep);
        frame = frame.Scaled(Vector3.One * (float)size);
        var center = new Vector3(p.X, (float)(Ground(terrain, p) + height + DesertFauna.Hip * size + .05 * power * Math.Cos(beat)), p.Y);
        view.put("bird", new Transform3D(frame, center));
        double arm = .12 + power * .66 * Math.Sin(beat), hand = .03 + power * (.50 * Math.Sin(beat - 1.15) - .10);
        // On the way up the hand draws in.
        double tuck = fold + .30 * power * Math.Max(0.0, Math.Cos(beat)) * (1.0 - fold);
        foreach (float side in new[] { -1f, 1f })
        {
            Basis mirror = Basis.FromScale(new Vector3(side, 1, 1));
            Basis wing = frame * new Basis(Vector3.Up, (float)(side * 1.1 * fold)) * new Basis(Vector3.Back, (float)(arm * (1.0 - fold) * side));
            Vector3 shoulder = center + frame * (mirror * DesertFauna.Shoulder);
            view.put("wing", new Transform3D(wing * mirror, shoulder));
            Basis tip = wing * new Basis(Vector3.Up, (float)(side * .9 * tuck)) * new Basis(Vector3.Back, (float)(hand * (1.0 - fold) * side));
            view.put("hand", new Transform3D(tip * mirror, shoulder + wing * (mirror * DesertFauna.Wrist)));
        }
    }

    private void oryx(LivingDesert view, Sand terrain, Vector2 p, double yaw, double beat, double speed, double alert, double phase)
    {
        Basis body = new Basis(Vector3.Up, (float)yaw);
        Vector3 head = body.Z;
        double h = terrain.@base(p.X, p.Y) + terrain.sheet(p.X, p.Y).X;
        double ahead = terrain.@base(p.X + head.X * .52, p.Y + head.Z * .52) + terrain.sheet(p.X + head.X * .52, p.Y + head.Z * .52).X;
        body *= new Basis(Vector3.Right, (float)(Math.Atan2(h - ahead, .52) + .088 * speed * Math.Sin(beat)));
        double browse = (1.0 - alert) * Mathf.SmoothStep(-.72, .06, Math.Sin(phase * .92));
        double y = .973 + speed * (.06 + .122 * Math.Sin(beat)) - .08 * browse;
        Vector3 center = new Vector3(p.X, (float)(h + y), p.Y);
        view.put("oryx", new Transform3D(body, center));
        Basis neck = body * new Basis(Vector3.Up, (float)(.22 * Math.Sin(phase * 1.34) * (1.0 - speed)));
        neck *= new Basis(Vector3.Right, (float)(1.92 * browse + .071 * Math.Cos(beat) * speed - .19 * alert));
        view.put("neck", new Transform3D(neck, center + body * new Vector3(0.0f, (float)(.104 - .28 * browse), .43f)));
        for (int leg = 0; leg < 4; leg++)
        {
            double side = leg % 2 != 0 ? -1.0 : 1.0;
            double front = leg < 2 ? 1.0 : -1.0;
            double cycle = beat + (leg < 2 ? .48 * side : 3.67 + .36 * side);
            Vector3 hip = center + body * new Vector3((float)(.132 * side), -.04f, (float)(.40 * front));
            Vector3 foot = center + body * new Vector3((float)(.147 * side), 0.0f, (float)(.412 * front + .49 * speed * Math.Sin(cycle)));
            foot.Y = (float)(terrain.@base(foot.X, foot.Z) + terrain.sheet(foot.X, foot.Z).X + .034 + speed * .31 * Math.Max(0.0, Math.Cos(cycle)));
            Vector3 knee = hip.Lerp(foot, .51f) + body.Z * (float)front * (float)(.089 + .096 * speed);
            segment(view, "upper", hip, knee, body.X);
            segment(view, "shin", knee, foot, body.X);
        }
    }

    public void segment(LivingDesert view, string key, Vector3 start, Vector3 end, Vector3 across)
    {
        Vector3 delta = end - start;
        Vector3 z = across.Cross(delta).Normalized();
        view.put(key, new Transform3D(new Basis(delta.Cross(z).Normalized(), delta, z), start));
    }
}
