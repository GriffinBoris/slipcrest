using Godot;
using System.Runtime.CompilerServices;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Terrain;

public partial class SandSimulation
{
    // Keep tiny lateral forces from loading one shoulder during a straight run.
    private static bool Significant(Vector2 v) => Abs(v.X) >= 1e-5f || Abs(v.Y) >= 1e-5f;

    // Clay is firmer here than there, and equally for everyone who comes by: X in patches
    // as wide as a tire, Y from lump to lump. Twenty metres of it lie side by side.
    private const int Batch = 512;
    private static readonly Vector2[] Kneaded = Knead();
    private readonly Vector2[] _clay = Kneaded;

    private Vector2 Clay(Vector2I cell) => _clay[(cell.Y & Batch - 1) * Batch + (cell.X & Batch - 1)];

    private static Vector2[] Knead()
    {
        // The patches push each other aside, so that no two of them lie equally far apart.
        var (wide, fine, push, pull) = (Patches(43, 31), Patches(100, 32), Patches(30, 33), Patches(30, 34));
        var clay = new Vector2[Batch * Batch];
        for (int i = 0; i < clay.Length; i++)
        {
            float x = i % Batch, z = i / Batch;
            (x, z) = (x + 16 * Firm(push, 30, x, z) - 8, z + 16 * Firm(pull, 30, x, z) - 8);
            clay[i] = new(Firm(wide, 43, x, z), Firm(fine, 100, x, z));
        }
        return clay;
    }

    private static float[] Patches(int count, int seed)
    {
        var firm = new float[count * count];
        for (int i = 0; i < firm.Length; i++) firm[i] = World.CoastalForest.Noise(i % count, i / count, seed);
        return firm;
    }

    // The whole table is made while the ground loads. No later pass gets to speed this up.
    [MethodImpl(MethodImplOptions.AggressiveOptimization)]
    private static float Firm(float[] patches, int count, float x, float z)
    {
        x = (x + Batch) * count / Batch;
        z = (z + Batch) * count / Batch;
        int left = (int)x, up = (int)z;
        x -= left;
        z -= up;
        x *= x * (3 - 2 * x);
        z *= z * (3 - 2 * z);
        int here = left % count, next = (left + 1) % count, row = up % count * count, below = (up + 1) % count * count;
        float a = patches[row + here] + (patches[row + next] - patches[row + here]) * x;
        float b = patches[below + here] + (patches[below + next] - patches[below + here]) * x;
        return a + (b - a) * z;
    }

    // What clay gives way to sticks together and gathers in lumps.
    private Vector2 Gather(Vector2 at, double mud)
    {
        if (mud <= 0) return at;
        var cell = Nearest(at);
        var climb = new Vector2(Clay(cell + Vector2I.Right).Y - Clay(cell + Vector2I.Left).Y, Clay(cell + Vector2I.Down).Y - Clay(cell + Vector2I.Up).Y);
        return at + climb * (float)(2.7 * mud);
    }

    // The rim of a rut in clay. Now it lies close to the edge, now a hand off, with
    // lumps further out.
    private Vector2 Fray(Vector2 at, Vector2 outward, double mud)
    {
        if (mud <= 0) return at;
        var clay = Clay(Nearest(at));
        return Gather(at + outward * (float)(mud * (3 * clay.X + 6 * Smooth(.70, .78, clay.Y))), mud);
    }

    // The swept contact and both shoulders form one batch. The rider
    // samples the published result before launching any airborne material.
    private (double, double, double) Cut(Vector2 a, Vector2 b, Vector2 axis, Vector2 margin, Vector2 soil, Wash wash,
        double patch, double rad, double load, double pressure, Vector2 force,
        int tread, double radius, double slip, double rotation, double omega, double scoop)
    {
        var across = new Vector2(axis.Y, -axis.X);
        double length = (b - a).Length();
        double sideBias = force.Dot(across) / rad, noseBias = force.Dot(axis) / (patch + length * .5);
        bool skew = Significant(force);
        int teeth = tread switch { 0 => 27, 1 => 13, 2 => 39, _ => 0 };
        double rate = teeth * SoilGrid.Pitch / radius;
        // Clay smears as soon as the tire slips a little. Only a clean roll leaves a print.
        double roll = 1 - Smooth(Mix(1, .2, wash.Mud), Mix(9, 2.4, wash.Mud), slip);
        double strength = roll * (1 - Smooth(2.48, 4.75, rate));
        // The ground under the mud is as good as firm.
        double bottom = wash.Bottom, carries = .98 * Smooth(0, .5, wash.Mud);
        double phase = rotation * teeth, direction = Sign(omega);
        double depthScale = 1 / (radius * (1 + 3 * scoop));
        double removed = 0, moment = 0, moisture = 0;
        int x0 = (int)Ceiling(Min(a.X, b.X) - (double)margin.X), x1 = (int)Floor(Max(a.X, b.X) + (double)margin.X);
        int z0 = (int)Ceiling(Min(a.Y, b.Y) - (double)margin.Y), z1 = (int)Floor(Max(a.Y, b.Y) + (double)margin.Y);
        for (int z = z0; z <= z1; z++)
            for (int x = x0; x <= x1; x++)
            {
                var local = new Vector2(x, z) - a;
                double along = local.Dot(axis), side = local.Dot(across);
                double reach = Max(-along, along - length);
                if (reach > patch || Abs(side) > rad + .61) continue;
                var cell = new Vector2I(x, z);
                var clay = wash.Mud > 0 ? Clay(cell) : default;
                // It tears unevenly, in its depth as well as along the walls.
                double soft = wash.Mud * (2 * (double)clay.Y - 1);
                double profile = (1 - Smooth(rad * .32, rad + .61, Abs(side) * (1 - .3 * soft))) * (1 - Smooth(0, patch, reach));
                if (skew) profile *= Clamp(1 + side * sideBias + (along - length * .5) * noseBias, .31, 1.69);
                double lug = 1;
                if (strength > .001)
                {
                    double track = side / rad, arc = phase + (along - length) * rate * direction, print = strength;
                    if (wash.Mud > 0)
                    {
                        // Firm clay takes the lugs, soft clay sticks to them. It smears along the walls.
                        print *= 1 - wash.Mud * (1 - Smooth(.25, .55, clay.X) * (1 - Smooth(.35, .75, Abs(track))));
                        arc += 5 * wash.Mud * clay.X;
                    }
                    if (tread == 1)
                    {
                        double edge = Cos(arc - 1.9 * track * track);
                        lug += print * (.64 * edge + .16 * (2 * edge * edge - 1));
                    }
                    else if (tread == 3) lug += roll * .36 * Cos(track * 10.5);
                    else
                    {
                        double stagger = Clamp(track * 3, -1, 1) * 1.32 - Abs(track) * 1.34;
                        lug += print * (tread == 0 ? .49 : .24) * Cos(arc + stagger);
                    }
                }
                double offset = _grid.Height(cell);
                double used = Max(0, -offset);
                double resistance = 1 + used * (6 - 3.3 * scoop) / (1 + used * depthScale);
                // The more so where it has been churned before.
                if (wash.Mud > 0) lug *= 1 + (.35 + .3 * Smooth(.03, .16, used)) * soft;
                double wet = soil.Y * .06;
                if (used > soil.X * .50)
                {
                    double cover = Smooth(.012, .079, _grid.FloorDepth(cell) - used);
                    double firm = Smooth(.50 * soil.X, 1.53 * soil.X, used) * (1 - cover);
                    wet += .94 * soil.Y * Smooth(.72 * soil.X, soil.X + .30, used);
                    wet *= 1 - .76 * cover;
                    resistance += firm * (.31 + .78 * wet) * (1 - .68 * scoop);
                }
                if (wash.Mud > 0) resistance /= 1 - carries * Smooth(.55 * bottom, bottom, used);
                double amount = Supply(cell, offset, load * profile * lug / resistance);
                Transfer(cell, -amount, pressure * profile * (.32 + .68 * lug));
                removed += amount;
                moment += amount * side;
                moisture += wet * amount;
            }
        if (removed < 1e-7) _grid.Flush();
        return (removed, moment, moisture);
    }

    // A distant rider under congestion still displaces the same total
    // volume. Put that rider's throw directly in two tapered shoulders.
    public double Bank(Vector2 a, Vector2 axis, Vector2 across, double length, double rad,
        double depth, double pressure, double bias)
    {
        int rows = (int)Ceiling(length), half = Clamp((int)Round(rad * .75, MidpointRounding.AwayFromZero), 1, 5);
        var stride = axis * (float)(length / rows);
        var shoulder = across * (float)(rad + 1.35);
        double share = .5 + .31 * bias, cut = Min(.052, depth), volume = 0;
        for (int i = 0; i < rows; i++)
        {
            var point = a + stride * (i + .5f);
            double removed = 0;
            for (int j = -half; j <= half; j++)
            {
                var cell = Nearest(point + across * j);
                double weight = 1 - .72 * j * j / (half * half);
                double offset = _grid.Height(cell);
                double amount = Supply(cell, offset, cut * weight / (1 + Min(2, Max(0, -offset) * 3)));
                Transfer(cell, -amount, pressure * weight, bank: true);
                removed += amount;
            }
            for (int sign = -1; sign <= 1; sign += 2)
            {
                double bank = removed * (sign > 0 ? share : 1 - share);
                int pieces = Max(2, (int)Ceiling(bank / .040));
                var edge = point + shoulder * sign;
                for (int j = 0; j < pieces; j++)
                {
                    double w = pieces >= 3 && (j == 0 || j == pieces - 1) ? .5 : 1;
                    Transfer(Nearest(edge), bank * w / Max(2, pieces - 1), bank: true);
                    edge += across * sign;
                }
            }
            volume += removed * SoilGrid.Pitch * SoilGrid.Pitch;
        }
        _grid.Flush();
        return volume;
    }

    // Resolve ties toward the same grid direction on both sides of
    // zero. Rounding outward makes a half-cell sweep skip the origin.
    private static Vector2I Nearest(Vector2 p) => new((int)Floor((double)p.X + .5), (int)Floor((double)p.Y + .5));

    // Soil dropped on a steep pile rolls off it. Without this a wheel spinning
    // in one place stacks a spike faster than the slopes can settle.
    private Vector2 Tumble(Vector2 at)
    {
        for (int roll = 0; roll < 4; roll++)
        {
            var cell = Nearest(at);
            double top = _grid.Height(cell), low = top - .057;
            if (top < .09) break;
            Vector2I way = default;
            for (int i = 0; i < 4; i++)
            {
                double next = _grid.Height(cell + Neighbours[i] * 2);
                if (next >= low) continue;
                low = next;
                way = Neighbours[i] * 2;
            }
            if (way == default) break;
            at += way;
        }
        return at;
    }

    private void Splat(Vector2 at, double amount)
    {
        if (_surface != null) at = Tumble(at);
        var i = (Vector2I)at.Floor();
        var f = at - (Vector2)i;
        Transfer(i, amount * (1 - (double)f.X) * (1 - (double)f.Y));
        Transfer(i + Vector2I.Right, amount * f.X * (1 - (double)f.Y));
        Transfer(i + Vector2I.Down, amount * (1 - (double)f.X) * f.Y);
        Transfer(i + Vector2I.One, amount * f.X * f.Y);
    }

    public void Deposit(Vector2 at, double amount, bool lateral)
    {
        if (lateral && amount > .04)
        {
            double spill = Smooth(.10, .24, _grid.Height(Nearest(at)) + amount * .54);
            if (spill > 0)
            {
                int pieces = Clamp((int)Ceiling(amount / .064), 5, 36);
                for (int j = 0; j < pieces; j++)
                {
                    var ray = Vector2.FromAngle((float)((j + 1) * 2.39996323));
                    Splat(at + ray * (float)(Mix(.66, 2.35, spill) * Sqrt(j + .3)), amount / pieces);
                }
                return;
            }
        }
        if (amount <= .18) Splat(at, amount);
        else
        {
            int count = (int)Ceiling(amount / .095);
            for (int j = 0; j < count; j++)
                Splat(at + Vector2.FromAngle((float)(j * 2.39996323)) * (float)(.65 * Sqrt(j)), amount / count);
        }
    }

    public void Flush() => _grid.Flush();

    // Loose sand rains down over an area. Landing a whole parcel on one spot
    // would leave a pointed cone that stands like a stone. Wet soil stays
    // together and lands as a lump.
    private void Rain(Vector2 at, double amount, double dry)
    {
        int count = Clamp((int)Ceiling(amount / .07), 1, 40);
        double clod = 1 - Smooth(.1, .5, dry), lump = 2.7 * Cbrt(amount);
        for (int j = 0; j < count; j++)
        {
            var ray = Vector2.FromAngle((float)(j * 2.39996323));
            double reach = 1.1 * Sqrt(j);
            if (clod > 0)
                reach = Mix(reach, lump * Sqrt(1 - Sqrt(1 - j / (double)count)) * (.55 + .9 * Clay(Nearest(at + ray * 4)).Y), clod);
            Splat(at + ray * (float)reach, amount / count);
        }
    }

    public void Impact(Vector2 at, double amount, Vector2 span, Vector2 motion, double dry)
    {
        double speed = motion.Length(), skid = dry * Smooth(1.4, 6.7, speed);
        bool spread = Significant(span);
        if (skid < .015)
        {
            Rain(at, amount * (spread ? .42 : 1), dry);
            if (spread)
            {
                Rain(at + span, amount * .29, dry);
                Rain(at - span, amount * .29, dry);
            }
        }
        else
        {
            var cell = Nearest(at);
            double offset = _grid.Height(cell);
            double mobile = (1 - _grid.Pressure(cell)) * (1 - Bond(cell, offset));
            double scour = Supply(cell, offset, Min(.013, amount * .32 * skid) * mobile);
            if (scour > 0) Transfer(cell, -scour);
            double residual = speed * .19 * dry;
            double steps = Min(.32, residual * residual / (2 * 9.81 * .48)) / SoilGrid.Pitch;
            var forward = motion / (float)speed;
            var run = forward * (float)steps;
            var wing = new Vector2(-forward.Y, forward.X);
            if (wing.Dot(span) < 0) wing = -wing;
            var across = span.Lerp(wing * Max(.81f, Abs(span.Dot(wing))), (float)skid);
            double core = amount * (spread ? .42 : 1) * (1 - .66 * skid);
            double tail = amount * .20 * skid, side = (amount - core - tail) * .5;
            Rain(at, core, dry);
            Rain(at + run * .41f + across, side, dry);
            Rain(at + run * .41f - across, side, dry);
            Rain(at + run, tail + scour, dry);
        }
        _grid.Flush();
    }
}
