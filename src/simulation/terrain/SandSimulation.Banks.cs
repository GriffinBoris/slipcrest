using Godot;
using static System.Math;
using static Slipcrest.Simulation.MathEx;
using Fronts = Godot.Collections.Array<Slipcrest.Simulation.Terrain.Slough>;

namespace Slipcrest.Simulation.Terrain;

public partial class SandSimulation
{
    private const int MaxFronts = 18;
    public double Release(Fronts slides, double clock, double next, Vector3 pos, double width, double loose, double stress, double shear)
    {
        if (clock < next || slides.Count >= MaxFronts || loose < .39 || stress < .33) return next;
        var n = Support(pos.X, pos.Z);
        var downhill = new Vector2(n.X, n.Z) / n.Y;
        double grade = downhill.Length();
        if (grade < .435 - .087 * Smooth(7, 21, shear)) return next;
        double pressure = .75 + .19 * stress + .02 * shear;
        double force = grade - .37 + .08 * Smooth(7, 21, shear);
        double strength = Clamp(force * 4.2 * loose * pressure, .1, 1);
        var at = new Vector2(pos.X, pos.Z);
        foreach (var front in slides)
            if (front.age < .24 && front.position.DistanceSquaredTo(at) < .17) return next;
        slides.Add(new Slough
        {
            position = at + downhill.Normalized() * (float)(width * .5 + .05),
            direction = downhill.Normalized(),
            width = Clamp(.17 + width + .14 * strength * loose, .26, .66),
            strength = strength,
            duration = .63 + strength * (1.96 + .79 * Smooth(.66, .95, loose)),
            speed = .67 + strength * .89,
            last = clock
        });
        return clock + .028;
    }

    public void Undercut(Fronts slides, double clock, Vector2 center, Vector2 side, double width, double spin)
    {
        if (slides.Count >= MaxFronts) return;
        foreach (var front in slides)
            if (front.undercut && front.position.DistanceSquaredTo(center) < .16) return;
        double reach = .5 * width + 1.08 * Pitch;
        double floor = Height(center.X, center.Y);
        for (int sign = -1; sign <= 1; sign += 2)
        {
            var rim = center + side * sign * (float)reach;
            double grade = (Height(rim.X, rim.Y) - floor) / reach;
            if (grade < .46 || slides.Count >= MaxFronts) continue;
            double speed = Clamp(.65 + .33 * grade, .83, 1.34);
            slides.Add(new Slough
            {
                position = rim,
                direction = -side * sign,
                undercut = true,
                speed = speed,
                duration = reach / speed + .016,
                strength = spin * Smooth(.37, .89, grade),
                last = clock,
                width = .22
            });
        }
    }

    private Vector4 Strata(Vector2 p) => Layers(p.X, p.Y, Sample(p.X, p.Y));

    public void Peel(Fronts slides, double clock, Vector2 at, Vector2 inward, double reach, double energy)
    {
        if (slides.Count >= MaxFronts - 3 || energy < .22) return;
        foreach (var front in slides)
            if (front.undercut && front.position.DistanceSquaredTo(at) < .18) return;
        var lip = at - inward * (float)reach;
        double drop = Height(lip.X, lip.Y) - Height(at.X, at.Y);
        if (drop < .057 + .37 * reach) return;
        var soil = Strata(lip);
        double mobile = (1 - .76 * soil.Y * soil.Z) * (.48 + .52 * soil.X);
        double strength = Smooth(.27, 1.04, drop / reach) * energy * mobile;
        if (strength < .095) return;
        double speed = .54 + .68 * Sqrt(strength);
        slides.Add(new Slough
        {
            position = lip,
            direction = inward,
            speed = speed,
            width = .32 + .44 * strength,
            last = clock + .092 + .215 * (1 - mobile),
            strength = Min(1.5, strength * 1.6),
            duration = reach / speed,
            undercut = true
        });
    }

    private bool Blocked(Vector2I a, Vector2I b, Vector2 span, double head)
    {
        if (span.LengthSquared() <= 2) return false;
        int steps = Max(Abs(a.X - b.X), Abs(a.Y - b.Y));
        for (int j = 1; j < steps; ++j)
        {
            var cell = a + Nearest(span * ((float)j / steps));
            if (Rock(cell) + _grid.Height(cell) > head) return true;
        }
        return false;
    }

    // Curved front with a finite kinetic head. Faster dry slides entrain
    // grains at the margins. Packed shoulders arrest the flow sooner.
    private bool Flow(Slough slide, double dt, double phase, ref double slid)
    {
        slide.age += dt;
        if (slide.age >= slide.duration) return false;
        var pos = slide.position;
        double headroom = 0, entrain = 1;
        if (!slide.undercut)
        {
            var n = Support(pos.X, pos.Y);
            var grade = new Vector2(n.X, n.Z) / n.Y;
            double along = grade.Dot(slide.direction);
            if (along > .03)
            {
                var local = Normal(pos.X, pos.Y);
                var fall = grade.Lerp(new Vector2(local.X, local.Z) / local.Y, .27f);
                float turn = (float)(.34 * Smooth(.03, .28, along));
                slide.direction = slide.direction.Lerp(fall.Normalized(), turn).Normalized();
                along = grade.Dot(slide.direction);
            }
            var material = Strata(pos);
            double friction = .387 + .091 * (1 - material.X) + .21 * material.Y;
            entrain = Smooth(.12, .42, along);
            double accel = (along - friction) * Mix(9.81, 5.1, entrain);
            slide.speed = Clamp(slide.speed + accel * dt, 0, 3.1);
            if (slide.speed < .24) return false;
            headroom = Min(.11, slide.speed * slide.speed / (2 * 9.81));
            slide.width = Min(1.54, slide.width + dt * slide.speed * (.064 + .16 * material.X));
        }
        var next = pos + slide.direction * (float)slide.speed * (float)dt;
        var across = new Vector2(-slide.direction.Y, slide.direction.X);
        double fade = 1 - Smooth(slide.duration * .58, slide.duration, slide.age);
        int half = Clamp((int)Round(slide.width * .5 / Pitch, MidpointRounding.AwayFromZero), 3, 20);
        double transferred = 0;
        for (int i = -half; i <= half; ++i)
        {
            double f = (double)i / half;
            double trail = Min(.24, slide.width * .21) * f * f;
            var edge = across * i - slide.direction * (float)(slide.undercut ? 0 : trail / Pitch);
            var a = Nearest(pos / (float)Pitch + edge);
            var b = Nearest(next / (float)Pitch + edge);
            if (a == b) continue;
            double source = _grid.Height(a), level = Rock(a) + source;
            double drop = level - Rock(b) - _grid.Height(b);
            double room = headroom * Smooth(0, .007, source);
            var span = (Vector2)(b - a);
            double head = drop - .29 * Pitch * span.Length() + room;
            if (head <= .0005 || Blocked(a, b, span, level + room)) continue;
            double cover = 1 - Smooth(.39, 1.1, Abs(f));
            double mobile = (1 - _grid.Pressure(a)) * (1 - .85 * Bond(a, source));
            double slab = .0085;
            if (slide.undercut && slide.width >= .31)
            {
                slab = .018 + .007 * Sin(a.X * .53 + Sin(a.Y * .37) + phase);
                double t = slide.age / slide.duration;
                slab *= .68 + .87 * Smooth(.16, .48, t) * (1 - Smooth(.51, .87, t));
            }
            double skin = (slide.undercut ? slab : .014 * entrain) * slide.strength * fade * cover * mobile;
            double supply = Max(0, source + skin) * (.55 + .43 * mobile);
            double amount = slide.undercut ? Min(.47 * head, skin * 1.45 + .002 * cover * fade)
                : Min(supply, Min(.67 * head, .034 * fade * cover));
            amount = Supply(a, source, amount);
            if (amount <= .00005) continue;
            Transfer(a, -amount, enqueue: false);
            Transfer(b, amount, enqueue: false);
            if (amount > .018) Wake(b);
            transferred += amount;
        }
        slide.position = next;
        slide.transport = Clamp(transferred / (.015 * (2 * half + 1)), 0, 1);
        slid += transferred * Pitch * Pitch;
        return true;
    }

    public double Cascade(Fronts slides, double clock, double phase, double slid)
    {
        for (int i = slides.Count - 1; i >= 0; --i)
        {
            var fan = slides[i];
            double dt = clock - fan.last;
            if (dt < .04) continue;
            fan.last = clock;
            if (!Flow(fan, Min(.06, dt), phase, ref slid)) slides.RemoveAt(i);
        }
        _grid.Flush();
        return slid;
    }
}
