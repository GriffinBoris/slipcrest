using Godot;
using Slipcrest.Audio;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Runtime;

public partial class EngineSound
{
    private readonly record struct Contact(Clip Surface, double Load, double Sink, double Slip, double Slide, double Depth, double Plane)
    {
        internal static Contact Read(Machine m, Tire wheel, double speed)
        {
            var soil = m.sand.soil;
            var point = wheel.hit;
            if (!wheel.contact)
            {
                // A fully extended wheel can still skim the free surface.
                // The last contact point is stale as soon as it leaves soil.
                var hub = m.p + m.basis * wheel.anchor + m.basis.Y * (float)wheel.compression;
                if (hub.Z >= Coast.Blend && !Wash.Contains(hub.X, hub.Z)) return default;
                var wash = soil.Water(hub.X, hub.Z, soil.Height(hub.X, hub.Z));
                var wet = WheelImmersion.Measure(wash.Depth, hub.Y, wheel.radius, wheel.width, !m.quad, m.basis.X.Y, wash.Surface);
                return new(Clip.Sand_Slow, 0, 0, 0, 0, wet.Height, Smooth(8, 19, speed));
            }
            var water = soil.Water(point.X, point.Z, point.Y + wheel.sink);
            var strata = TerrainField.Sundial(point.X, point.Z);
            Clip surface = water.Mud > .18 ? Clip.Mud :
                SandSimulation.Salt(point.X, point.Z) > .38 ? Clip.Salt :
                strata.X > .54 || Coast.Sample(point.X, point.Z).X < -.36 ? Clip.Rock :
                strata.Y > .62 ? Clip.Gravel :
                wheel.loose < .23 || soil.Packed(point.X, point.Z) > .66 ? Clip.Packed : Clip.Sand_Slow;
            double load = Clamp(wheel.force * m.physics.Wheels.Length / (m.mass * 9.81), 0, 2);
            double slide = Atan2(Abs(wheel.lateral_slip), Max(1, speed));
            double plane = Smooth(11, 25, speed) * Smooth(.06, .19, water.Depth);
            return new(surface, load, wheel.sink, Abs(wheel.slip), slide, water.Depth, plane);
        }
    }

    private void ContactSound(Machine m, double dt)
    {
        double speed = m.v.Length(), roll = Smooth(.25, 4, speed), fast = Smooth(4, 24, speed);
        double water = 0, edge = 0, bump = 0, mud = 0;
        var wheels = m.physics.Wheels;
        Span<double> levels = stackalloc double[Clip.Plane - Clip.Sand_Slow + 1];
        levels.Clear();
        Clip surface = Clip.Sand_Slow;
        double largest = 0;
        foreach (var wheel in wheels)
        {
            var c = Contact.Read(m, wheel, speed);
            if (!wheel.contact && c.Depth <= 0) continue;
            double spin = Smooth(1, 18, c.Slip);
            double slide = Smooth(.05, .58, c.Slide);
            double motion = Max(spin, roll * (.35 + .65 * fast));
            double wet = Smooth(.005, .15, c.Depth);
            double force = Sqrt(c.Load) * motion * (1 + .65 * Smooth(.01, .14, c.Sink));
            double dry = force * (1 - .82 * wet);
            double deep = Smooth(.08, .29, c.Depth);
            int slot = c.Surface - Clip.Sand_Slow;
            levels[slot] += dry;
            if (c.Surface == Clip.Sand_Slow)
            {
                levels[slot] -= dry * fast;
                levels[Clip.Sand_Fast - Clip.Sand_Slow] += dry * fast;
                levels[Clip.Carve - Clip.Sand_Slow] += dry * Max(spin, slide);
            }
            if (c.Surface == Clip.Mud)
            {
                levels[Clip.Spin - Clip.Sand_Slow] += force * spin;
                mud += force;
            }
            if (force > largest) { largest = force; surface = c.Surface; }
            double spray = wet * motion;
            levels[Clip.Shallow - Clip.Sand_Slow] += spray * (1 - deep);
            levels[Clip.Deep - Clip.Sand_Slow] += spray * deep * (1 - c.Plane);
            levels[Clip.Plane - Clip.Sand_Slow] += spray * c.Plane;
            water = Max(water, wet);
            edge = Max(edge, force * Max(spin, slide));
            bump = Max(bump, wheel.strike);
        }
        for (int i = 0; i < levels.Length; i++)
        {
            double gain = levels[i] / wheels.Length * (i >= Clip.Shallow - Clip.Sand_Slow ? .48 : .29);
            Loop(Clip.Sand_Slow + i, Bus.Ground, gain, .74 + .48 * fast);
        }
        bool wetNow = water > (_wet ? .01 : .09);
        if (wetNow != _wet && speed > 1.5) Hit(wetNow ? Clip.Entry : Clip.Exit, .2 + .48 * fast);
        _wet = wetNow;
        _scatter -= dt;
        if (_scatter <= 0 && (edge > .21 || mud > .6 || m.sand_work > .38 && speed > 2) && m.grounded)
        {
            bool near = _mix.Between(0, 1) > .5;
            var sound = mud > .3 ? near ? Clip.Suction : Clip.Clods : near ? Clip.Roost : Clip.Scatter;
            Hit(sound, .14 + .15 * Min(1, edge), 1, _mix.Between(-.55, .55), Bus.Ground);
            _scatter = _mix.Between(.24, .83);
        }

        Loop(Clip.Shock, Bus.Body, .21 * Min(1, m.surface_pulse) * roll);
        Loop(Clip.Rattle, Bus.Body, .12 * (fast + Min(1, m.side_load)) * (m.grounded ? 1 : 0));
        Loop(_kind is Machine.MX or Machine.TWIN ? Clip.Chain : Clip.Belt, Bus.Body, .076 * roll, .57 + fast);
        bool crash = m.disabled > 0;
        _landing -= dt;
        // A machine that ends up on its roof goes quiet without another blow.
        if (crash && !_crash && m.impact > .5)
        {
            Hit(surface is Clip.Rock or Clip.Gravel ? Clip.Rock_Hit : Clip.Sand_Hit, .86);
            Hit(_kind is Machine.MX or Machine.TWIN or Machine.UTILITY ? Clip.Fall : Clip.Metal_Hit, .54);
        }
        else if (_landing <= 0)
        {
            if (m.impact > Max(.14, _impact + .025))
            {
                Hit(m.mass < 230 ? Clip.Light : m.mass < 690 ? Clip.Medium : Clip.Heavy, .24 + .6 * m.impact);
                _landing = .18;
            }
            else if (bump > .58 && _bump < .32) Hit(Clip.Bottom, .33 * bump);
            else if (!m.grounded && _grounded && speed > 4) Hit(Clip.Top, .18);
        }
        _crash = crash;
        _grounded = m.grounded;
        _impact = m.impact;
        _bump = bump;
    }
}
