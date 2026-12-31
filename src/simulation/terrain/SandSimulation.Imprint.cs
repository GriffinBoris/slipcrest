using Godot;
using Slipcrest.Simulation.Multiplayer;
using static System.Math;
using static Slipcrest.Simulation.MathEx;
using Fronts = Godot.Collections.Array<Slipcrest.Simulation.Terrain.Slough>;

namespace Slipcrest.Simulation.Terrain;

public partial class SandSimulation
{
    private RandomNumberGenerator _random = null!;
    private GrainWorld _grains = null!;
    private Fronts _slides = null!;
    public double Clock { get; set; }
    public double Tossed { get; set; }
    public double Shifted { get; set; }
    public double ReleaseTime { get; set; }
    public int Touched { get; set; }
    public bool BankOnly { get; set; }

    public void BindContact(RandomNumberGenerator random, GrainWorld grains, Fronts slides)
    {
        _random = random;
        _grains = grains;
        _slides = slides;
    }

    public static bool Moving(double length, double slip, double load) =>
        load > 0 && length <= 22 && (length >= .01 || slip >= .5);

    // A spinning tread can keep cutting at rest. A discontinuous pose cannot
    // sweep a trench across the world. Distances below are in grid cells.
    public SweepStream? Stream { get; set; }

    public Vector3 Imprint(Vector3 pos, Vector3 last, double width, double load, double slip, double dt,
        double rotation, double radius, double omega, Vector2 heading, double shear, double lateral,
        double loose, double plunge, double caught, double sink, double drive, int tread)
    {
        if (Under(pos.X, pos.Z, pos.Y)) return default;
        if (Stream != null) return Stream.Record(this, pos, last, width, load, slip, rotation, radius, omega, heading,
            shear, lateral, loose, plunge, caught, sink, drive, tread);
        return Sweep(pos, last, width, load, slip, dt, rotation, radius, omega, heading, shear, lateral,
            loose, plunge, caught, sink, drive, tread);
    }

    internal Vector3 Sweep(Vector3 pos, Vector3 last, double width, double load, double slip, double dt,
        double rotation, double radius, double omega, Vector2 heading, double shear, double lateral,
        double loose, double plunge, double caught, double sink, double drive, int tread)
    {
        var a = new Vector2(last.X, last.Z) / (float)Pitch;
        var b = new Vector2(pos.X, pos.Z) / (float)Pitch;
        var axis = b - a;
        double length = axis.Length();
        if (!Moving(length, slip, load)) return default;
        var forward = heading.Normalized();
        if (!Significant(forward)) forward = Vector2.Up;
        axis = length > .105 ? axis / (float)length : forward;
        var across = new Vector2(axis.Y, -axis.X);
        double chord = 2 * Sqrt(Max(0, sink * (2 * radius - sink)));
        double transverse = Abs(axis.Cross(forward));
        double span = Mix(width, Max(width, chord), transverse * Min(1, caught * 1.4));
        double shoulder = Min(width * .20, sink * (.28 + .30 * loose)) * (1 - .56 * transverse);
        double rad = (span * .5 + shoulder) / Pitch;
        double loaded = shear * omega > 0 ? drive * Smooth(1.8, 9, Abs(shear)) : 0;
        double auger = loaded * (1 - Smooth(.25, 1.4, length));
        double lip = auger > 0 ? Smooth(.24, .74, -Sample(pos.X, pos.Z)) : 0;
        double patch = 1.92 + auger * Max(0, Min(chord * .44 / Pitch, 4.35) - 1.92) * (1 - .55 * lip);
        var margin = axis.Abs() * (float)patch + across.Abs() * (float)(rad + .61);
        double sorted = Sin(pos.X * 1.97 + Sin(pos.Z * .45)) * Sin(pos.Z * 2.44);
        double stress = Clamp(Pow(load, .77), .04, 2.25) * (1 + sorted * .11);
        double travel = Min(1, length * .5);
        double spin = slip * dt / Sqrt(1 + slip * slip / 3025);
        double scoop = Smooth(1.2, 18, Abs(shear));
        double dwell = 1 - Smooth(.2, 2.2, length);
        double slide = Smooth(.38, 4.8, Abs(lateral));
        double rake = loaded * Smooth(.16, 1.6, length) * Smooth(.72, 2.2, Abs(lateral));
        rake *= (.58 + .42 * loose) * (1 - .32 * plunge);
        double blade = (.012 + .0009 * Min(15, slip)) * travel;
        blade *= (.64 + .96 * loose + .36 * slide) * (1 + .49 * plunge);
        blade *= 1 + .40 * loose * (1 - slide) * (1 - plunge) * (1 - .85 * scoop);
        blade += spin * (.014 + .045 * dwell);
        blade += loaded * (spin * Mix(.036, .021, auger) + travel * .013) * (.6 + .63 * loose);
        blade += rake * (travel * .042 + spin * .071);
        blade += travel * (.051 * caught + .029 * slide * transverse) * (.42 + loose);
        double sweep = Smooth(.05, 1.9, length);
        double coverage = Max(1, 1.89 * length / (length + patch));
        double powder = Smooth(.68, .97, loose) * (1 - Smooth(2.6, 7, length));
        blade *= 1 + powder * (.13 * slide + .19 * loaded + .11 * plunge);
        double bite = .16 + .24 * loose + .11 * slide + .12 * loaded;
        blade *= Mix(1 + .16 * auger * (1 - lip), (1 + bite) * coverage, sweep);

        // A sliding tire shaves a wide shallow fan and throws it into a berm.
        // Only repeated sweeps over one spot dig a trench, as a burnout does.
        double broadside = Smooth(2, 7, Abs(lateral));
        if (broadside > 0 && length > 1)
        {
            double excess = blade * stress - (sink + radius * (.19 + .13 * plunge + .075 * caught));
            if (excess > 0)
            {
                double crossing = Smooth(5, 14, length * Pitch / Max(.0001, dt));
                blade -= crossing * broadside * excess * (excess / (.045 + excess)) / stress;
            }
        }
        var soils = Layering(pos.X, pos.Z).Layer;
        // Network sweeps carry horizontal positions only. Read the same
        // deformed bed for local, authoritative and reconstructed contacts.
        var water = Moist(pos.X, pos.Z);
        blade *= (1 - .57 * water.Beach) * (1 - .5 * water.Mud * dwell);
        double dry = loose * (1 - .45 * soils.Y) * (1 - .64 * Smooth(1.2, 4.2, length));
        double agitation = Smooth(.21, .92, Max(scoop, slide * .54));
        double press = travel * Min(1.6, stress) * (.55 - .15 * dry) * (1 - agitation);
        double cover = Cover(pos.X, pos.Z);
        if (agitation < .55 && travel > 0 && loose < .48)
        {
            double line = Smooth(.70, .99, Sample(pos.X, pos.Z, Channel.Pressure)) * (1 - agitation) * cover;
            press *= 1 + .24 * line;
            blade *= 1 - .16 * line;
        }
        press -= agitation * Min(.43, .31 * travel + spin * 1.7) * (.65 + .35 * dry);
        blade *= 1 + dry * (.08 + .16 * agitation);
        var left = new Vector2(forward.Y, -forward.X);
        var wall = left * Sign(lateral);
        if (BankOnly && length > 1)
        {
            Shifted += Bank(a, axis, across, length, rad, blade * stress, press, wall.Dot(across) * slide);
            return default;
        }
        double engaged = slide * Smooth(.08, .87, caught);
        var force = wall * (float)(.57 * engaged + .23 * rake * slide) - forward * (float)(.29 * loaded * scoop * Sign(shear));
        var (removed, balance, damp) = Cut(a, b, axis, margin, soils, water, patch, rad, blade * stress,
            press, force, tread, radius, slip, rotation, omega, scoop);
        if (removed < .0000001) return default;
        damp = Max(damp / removed, Max(water.Mud, .83 * water.Beach));

        // Split exactly the mass removed among the raised outer lip, side
        // berms and the airborne stream. No visual particle adds volume.
        double churn = Max(scoop, (.12 + .38 * loose) * Smooth(.63, 4.2, Abs(shear)));
        churn = Max(churn, Max(.8 * slide, plunge));
        double pickup = omega * shear > 0 ? Smooth(2.5, 9.5, Abs(shear)) * (.45 + .55 * loose) * (1 - .74 * slide) : 0;
        double eject = removed * Max(churn * (.41 + .44 * dwell), pickup * (.60 + .25 * dwell));
        eject += (removed - eject) * loaded * (.32 + .27 * auger);
        bool rolling = rake > .015;
        double ridge = removed * rake * slide * (.22 + .13 * loose + .105 * lip);
        eject *= 1 - .29 * rake * slide;
        ridge = Min(ridge, (removed - eject) * .8);
        double berm = removed - eject - ridge;
        double clogged = .35 * water.Mud * dwell * scoop;
        if (clogged > 0)
        {
            // Mud sticks to the tread. A wheel that spins on the spot drops much of it right behind,
            // each lump somewhere else on the same round heap, until that is high enough to throw over.
            double back = Sign(shear) * (.5 * chord / Pitch + 5.5);
            double wide = Sqrt(1 - Sqrt(1 - Mathf.PosMod(rotation * 97 / Tau, 1)));
            var drop = Vector2.FromAngle((float)(rotation * 61)) * (float)wide;
            var pile = Gather(b + forward * (float)(5.5 * drop.X - back) + left * (float)((rad + 4) * drop.Y), .6 * water.Mud);
            clogged *= eject * (1 - Smooth(.04, .20, _grid.Height(Nearest(pile))));
            eject -= clogged;
            Deposit(pile, clogged, false);
        }
        var outer = across * Sign(wall.Dot(across));
        double shelf = rad + 1.8 + 1.4 * sorted + Min(4, Abs(lateral) * .45);
        if (ridge > 0)
        {
            var heap = b + (Significant(outer) ? outer : wall) * (float)shelf;
            var tail = axis * (float)(.62 + length * .56);
            var toe = heap + (Significant(outer) ? outer : wall) * (float)(1.45 + .7 * loose);
            Deposit(heap, ridge * .47, rolling);
            Deposit(toe - tail, ridge * .34, rolling);
            Deposit(heap - tail * 1.16f, ridge * .19, rolling);
        }
        balance = Clamp(.5 + .22 * balance / (removed * rad) + .29 * Tanh(lateral * .36) * left.Dot(across), .09, .91);
        double shove = berm * Min(.69, .36 * caught + .16 * engaged + .22 * powder * caught) * transverse * slide;
        if (shove > .000001)
        {
            double reach = Max(rad, .5 * chord / Pitch);
            var bow = b + wall * (float)(.5 * width / Pitch + 1.42);
            var nose = wall * (float)(1.34 * engaged) + axis * (float)(.92 * transverse);
            int samples = Clamp((int)Ceiling(2 * reach), 3, 18);
            double weight = .72 * engaged;
            double divisor = samples - weight * (samples * samples - 1) / (3.0 * samples);
            for (int i = 0; i < samples; ++i)
            {
                double u = 2 * (i + .5) / samples - 1;
                var edge = bow + forward * (float)(reach * u) + nose * (float)(1 - u * u);
                double portion = shove * (1 - weight * u * u) / divisor;
                Deposit(edge, portion * .63, rolling);
                Deposit(edge + wall * 1.37f, portion * .37, rolling);
            }
            berm -= shove;
        }
        int count = Max(1, (int)Ceiling(length)), rows = Clamp((int)Ceiling(berm / count / .128), 1, 6);
        // A rolling tire leaves a torn rim. A sliding one pushes a closed wall before it.
        double torn = water.Mud * (1 - slide) * (1 - .7 * dwell);
        for (int i = 0; i < count; ++i)
        {
            var center = a.Lerp(b, (float)((i + .5) / count));
            double scatter = _random.RandfRange(-.19f, .36f) * loose;
            var spread = across * (float)(rad + 1.18 + scatter * 2 + Min(3.8, Abs(lateral) * .42));
            for (int row = 0; row < rows; ++row)
            {
                var reach = spread + across * row * 1.15f;
                Deposit(Fray(center + reach, across, torn), berm * balance / (count * rows), rolling);
                Deposit(Fray(center - reach, -across, torn), berm * (1 - balance) / (count * rows), rolling);
            }
        }
        _grid.Flush();
        if (Stream?.Repair is { Active: true, Preview: true }) return default;
        var kick = eject > .00000001 ? Launch(pos, forward, axis, across, length, eject, shear, lateral,
            slide, dwell, pickup, rake, loaded, plunge, omega, radius, loose, damp, Max(cover, water.Mud)) : Vector3.Zero;
        var at = new Vector2(pos.X, pos.Z);
        if (rake * slide > .26 && stress > .34 && Significant(outer))
            Peel(_slides, Clock, at, -outer, shelf * Pitch, rake * Min(1, stress));
        if (caught > .33 && sink > .05 && stress > .85 && rake * slide <= .26 && Abs(lateral) > .48)
            Peel(_slides, Clock, at, -wall, width * .54 + sink, Min(1, caught * stress));
        if (dwell * scoop > .5 && stress > .28) Undercut(_slides, Clock, at, across, width, dwell * scoop);
        if (length >= .13 || slip >= 2)
            ReleaseTime = Release(_slides, Clock, ReleaseTime, pos, width, loose, stress, Abs(shear));
        Shifted += removed * Pitch * Pitch;
        Touched++;
        return kick;
    }

    private Vector3 Launch(Vector3 pos, Vector2 forward, Vector2 axis, Vector2 across, double length, double eject,
        double shear, double lateral, double slide, double dwell, double pickup, double rake, double loaded,
        double plunge, double omega, double radius, double loose, double damp, double cover)
    {
        double release = _random.Randf();
        double speed = Min(9, .96 + .37 * Abs(shear) + .82 * slide) * Mix(.74, 1.23, release);
        speed = Mix(speed, Min(6.3, .82 + .14 * Abs(shear)), dwell);
        double tip = Min(13.2, .93 + .61 * Abs(shear));
        double crest = Smooth(.63 * dwell, 1, release);
        speed = Mix(speed, tip * Mix(.64 - .31 * dwell, 1.24, crest), pickup);
        double side = _random.RandfRange(-.195f, .195f) * speed + Clamp(lateral * .74, -5.7, 5.7);
        side += rake * Clamp(lateral * .87, -6, 6) * (.46 + release);
        var left = new Vector2(forward.Y, -forward.X);
        var velocity = left * (float)side - forward * (float)speed * Sign(shear);
        double surface = Height(pos.X, pos.Z), buried = Max(0, -Sample(pos.X, pos.Z));
        double up = (.94 + speed * .56 + Min(.52, buried) * 3.05 + plunge * 2.6) * _random.RandfRange(.78f, 1.26f);
        up += loaded * (.92 + .51 * Sqrt(2 * 9.81 * Min(1, buried)) + .78 * release);
        var kick = new Vector3(velocity.X, (float)up, velocity.Y);
        var spread = Vector2.Zero;
        double fine = -1;
        if (length > .18)
        {
            double fling = Clamp((Abs(omega) * radius - Abs(shear)) * .077, 0, 1);
            kick.Y = (float)(kick.Y + (1.77 * fling + 1.06 * slide) * (.53 + .62 * loose));
            spread = across * (float)(.68 + .66 * loose + slide) + axis * (float)length * .36f;
        }
        double split = loaded * Max(Smooth(.075, .24, buried), Smooth(.15, .64, rake));
        if (split > 0)
        {
            double heel = (1 - Smooth(.08, .54, release)) * loaded;
            fine = Mix(.5, Clamp(.28 + .47 * release + .24 * loose - .28 * damp, 0, 1), split);
            kick.Y = (float)(kick.Y * (1 - heel * .43 * split));
            kick += new Vector3(left.X, 0, left.Y) * (float)side * (float)(.23 * heel + .16 * rake) * (float)split;
        }
        double heavy = loaded * (1 - Smooth(3, 6, length)) * Smooth(3, 20, Abs(shear));
        heavy *= Max(Smooth(.08, .21, buried), Smooth(.21, .67, damp)) * cover;
        if (heavy > 0)
        {
            double clod = heavy * Smooth(.38, .92, damp + .36 * (1 - release));
            fine = Clamp((fine >= 0 ? fine : .5) + .17 * heavy * release - .36 * clod, 0, 1);
            kick.Y = (float)(kick.Y * (1 + .17 * heavy * release - .30 * clod));
        }
        kick *= (float)(1 - .081 * damp);
        spread *= (float)(1 - .52 * damp);
        const double lift = .046;
        var point = new Vector3(pos.X, (float)(surface + lift), pos.Z);
        double depth = WaterLevel(pos.X, pos.Z) - surface;
        if (depth > 0)
        {
            // Wet soil caught between the lugs follows the rotating tread
            // up to its release height. The chord points along actual slip.
            var sweep = new Vector2(kick.X, kick.Z);
            double wet = Smooth(.01, .12, depth) * Smooth(.7, 3.5, Abs(shear));
            double rise = Mix(.022, lift, release);
            double reach = Sqrt(Max(0, rise * (2 * radius - rise)));
            var offset = sweep.Normalized() * (float)(reach * wet);
            point.Y = (float)(surface + Mix(lift, rise, wet));
            point += new Vector3(offset.X, 0, offset.Y);
        }
        _grains.Launch(point, kick, eject, spread, Clock, damp, fine);
        Tossed += eject;
        return kick;
    }
}
