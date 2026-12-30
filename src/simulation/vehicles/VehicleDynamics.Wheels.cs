using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    private Tire[] _wheels = [];
    public Vector3 Force { get; private set; }
    public Vector3 Moment { get; private set; }
    public Vector3 Surface { get; private set; }
    public int Contacts { get; private set; }
    public int Fronts { get; private set; }
    public double LandingSpeed { get; private set; }
    public double BankLoad { get; private set; }
    public double Reaction { get; set; }
    public double RutDepth { get; set; }
    public double Dust { get; set; }
    public double Skid { get; set; }
    public double SandWork { get; private set; }
    public double Pulse { get; private set; }

    private double FloorAt(SandSimulation sand, Tire w, Vector3 center, Basis basis, double footprint)
    {
        double x = center.X, z = center.Z;
        double level = _kind == 2 ? sand.TireHeight(x, z) : sand.Height(x, z);
        // At speed a bike's wider rear tire is supported by the shoulders
        // of the narrow front groove, without averaging away the grade.
        if (!_quad && !w.front && Abs(_speed) > 1)
        {
            var span = basis.X * (float)(w.width * footprint * .5);
            double edges = sand.Offset(x - span.X, z - span.Z) + sand.Offset(x + span.X, z + span.Z);
            level += (edges * .5 - sand.Offset(x, z)) * .5 * Smooth(1, 12, Abs(_speed));
        }
        if (_turn.Breakout > 0 && !_digging)
        {
            double dx = basis.Z.X * .155, dz = basis.Z.Z * .155;
            double drop = w.radius - Sqrt(w.radius * w.radius - .155 * .155);
            level = Max(level, Max(sand.Height(x + dx, z + dz), sand.Height(x - dx, z - dz)) - drop);
        }
        return level;
    }

    private double Sidewall(SandSimulation sand, Tire w, Vector3 center, Vector3 left, double footprint,
        double speed, double planar, double surfaceCut)
    {
        double cut = Smooth(.09, .65, Abs(speed) / Max(1, planar)) * Smooth(1.25, 6, Abs(speed));
        double ridge = 0, berm = 0;
        if (cut > 0)
        {
            var edge = center + left * Sign(speed) * (float)(w.width * footprint * .5 + .095);
            double floor = Min(.13, Max(0, -surfaceCut - .075));
            double bite = 1 - Smooth(6, 18, Abs(_speed));
            double bank = sand.Offset(edge.X, edge.Z);
            ridge = Smooth(.015, .136, bank + .84 * floor * bite);
            berm = Smooth(.015, .16, bank);
        }
        double pressure = cut * (.64 + .34 * w.loose + .52 * ridge);
        w.caught = Mix(w.caught, pressure, 1 - Exp(-_dt * (cut > 0 ? 11 : 7)));
        return berm;
    }

    private double Powered(double slip, double along, bool clutchPressed)
    {
        if (clutchPressed || slip * _throttle <= 0) return 0;
        double fraction = Abs(slip) / Max(.1, Abs(slip) + Abs(along));
        double pickup = .32 + .68 * Smooth(.08, .8, fraction);
        double transfer = Max(Max(_spinup, _climb), Max(_turn.Slide, _turn.Oversteer));
        return Abs(_throttle) * Max(pickup, transfer);
    }

    private void Pickup(Tire w, double load)
    {
        double rolling = Abs(w.speed) * w.radius;
        double pickup = 0;
        if (load > 10 && w.contact)
        {
            double pressure = Clamp(load / _leg.Load, 0, 1.4);
            double stir = Smooth(.1, 6, rolling + w.slip);
            pickup = pressure * w.loose * stir * (1.7 + .13 * Min(20, w.slip));
            Dust += _dt * pickup * (.013 + .017 * w.plow) * (1 - Dust) / _wheels.Length;
        }
        w.grit += _dt * (pickup * (1 - w.grit) - w.grit * Smooth(4, 44, rolling) * 3.7);
    }

    // The contact order is significant. A trailing wheel reads the material
    // and height published by the leading wheel during this very tick.
    public void StepWheels(SandSimulation sand, Vector3 position, Basis basis, Vector3 v, Vector3 spin,
        double drive, double steer, double coupling, double footprint, double brake, double airDrag,
        bool clutchPressed, double dust)
    {
        if (coupling > 0)
        {
            var l = _wheels[^2];
            var r = _wheels[^1];
            double exchange = (l.speed - r.speed) * .5 * (1 - Exp(-coupling * _dt));
            l.speed -= exchange;
            r.speed += exchange;
        }
        Force = Vector3.Down * (float)_mass * 9.81f - v * v.Length() * (float)airDrag;
        Moment = Surface = default;
        Contacts = Fronts = 0;
        Reaction = RutDepth = LandingSpeed = SandWork = BankLoad = Skid = Pulse = 0;
        Dust = dust;
        Buoyed = 0;
        double leftWake = 0, rightWake = 0;
        double fore = double.NegativeInfinity, aft = fore;
        _swell = 0;
        foreach (var w in _wheels)
        {
            var arm = basis * w.anchor;
            var center = position + arm;
            double floor = FloorAt(sand, w, center, basis, footprint);
            var contactNormal = sand.Normal(center.X, center.Z);
            var plane = sand.Support(center.X, center.Z);
            var n = contactNormal.Lerp(plane, .69f).Normalized();
            double radius = w.radius;
            double gap = ((center.Y - floor) * n.Y - radius) / Max(.45, n.Dot(basis.Y));
            var wash = sand.Water(center.X, center.Z, floor);
            if (wash.Depth > 0)
            {
                if (Max(fore, aft) == double.NegativeInfinity && center.Z < Coast.Blend)
                    _swell = Surf.Rise(center.X, center.Z, v.X, v.Z, sand.SeaClock);
                if (w.front) fore = Max(fore, wash.Surface);
                else aft = Max(aft, wash.Surface);
            }
            WheelImmersion wet = default;
            double paddle = 0;
            double lead = w.anchor.X < 0 ? rightWake : leftWake;
            bool old = w.contact;
            w.contact = gap < _leg.Sag && basis.Y.Dot(n) > .18;
            w.steer = (w.front ? steer : 0) + (_wear ? .042 * w.bend * Sign(_quad ? w.anchor.X : w.anchor.Z) : 0);
            bool driven = !w.front;
            double engine = driven ? drive / (_quad ? 2 : 1) : 0;
            double load = 0, push = 0;
            w.roost = default;
            w.slip = w.shear = w.plow = w.lateral_slip = 0;
            w.strike = Max(0, w.strike - _dt * 7);
            if (w.contact)
            {
                ++Contacts;
                if (w.front) ++Fronts;
                var fwd = basis.Z.Rotated(basis.Y, (float)w.steer).Slide(n).Normalized();
                var left = n.Cross(fwd);
                var motion = v + spin.Cross(arm);
                double surfaceCut = sand.Offset(center.X, center.Z);
                double berm = Sidewall(sand, w, center, left, footprint, motion.Dot(left), motion.Slide(n).Length(), surfaceCut);
                double oldSink = w.sink;
                var layers = sand.TireLayers(center.X, center.Z, surfaceCut, wash);
                if (wash.Mud > 0 && center.Z >= Coast.Blend)
                {
                    layers.X = (float)Mix(layers.X, .91, wash.Mud);
                    layers.Y = (float)Mix(layers.Y, 1, wash.Mud);
                }
                w.loose = layers.X;
                w.moisture = layers.Y;
                double cohesion = (double)layers.Y * layers.Z;
                w.sink = Sink(oldSink, gap, w.width, w.area, radius, motion.Dot(n), w.loose, cohesion, w.speed, surfaceCut, w.caught, driven);
                // Hard rock supports a tire as soon as the overlying
                // sediment is exhausted, including in a refilled rut.
                if (w.sink - surfaceCut > TerrainField.ThinCover)
                    w.sink = Min(w.sink, sand.SupportDepth(center.X, center.Z, surfaceCut));
                gap += w.sink / Max(.65, n.Dot(basis.Y));
                w.compression = Clamp(-gap, -_leg.Sag, _leg.Travel);
                var leg = arm + basis.Y * (float)w.compression;
                var surfaceV = v + spin.Cross(leg);
                // Short waves in soft material pass through the contact patch
                // faster than the leg can follow them, and a tire climbing or
                // sliding out of its own cut shears the lip away. Neither may
                // act as a ramp, or the machine skips across the sand.
                double flow = Shearing(layers.X, layers.W);
                double blur = flow * Max(Smooth(.5, 3, Abs(surfaceV.Dot(left))), Smooth(5, 14, Abs(_speed)));
                blur = Max(blur, .83 * wash.Mud * Smooth(2, 9, Abs(_speed)));
                var face = blur > 0 ? n.Lerp(plane, (float)blur).Normalized() : n;
                double normalSpeed = surfaceV.Dot(face);
                double rate = (w.sink - oldSink) / _dt;
                double strike = Smooth(2, 8, -normalSpeed);
                w.strike = Max(w.strike, strike);
                LandingSpeed = Max(LandingSpeed, -normalSpeed);
                load = Load(normalSpeed, rate, gap, w.compression, w.loose, w.bend, w.failure, old, w.force);
                if (wash.Depth > 0)
                {
                    wet = Immersion(w, wash, position.Y + leg.Y, basis, lead, v, spin);
                    // The spring carries both the ground and the water. Only
                    // the part of that load borne by the bed makes grip, so a
                    // tire that rides up on the water lets go of the ground.
                    paddle = WaterLoad(w, wet, basis, arm, v, spin, out double lift);
                    load = Max(0, load - Max(0, lift) * n.Y);
                }
                w.bend = Bend;
                if (gap < -_leg.Travel) BumpStop(leg, face, -_leg.Travel - gap);
                w.hit = center - n * (float)radius + basis.Y * (float)w.compression;
                Surface += n;
                double along = surfaceV.Dot(fwd), side = surfaceV.Dot(left), slip = w.speed * radius - along;
                double relative = load / _leg.Load;
                double carcass = Clamp(side * .22, -1, 1) * Min(1, relative);
                w.sidewall = Mix(w.sidewall, carcass, 1 - Exp(-_dt * 19));
                if (_wear)
                    w.tread_loss = Min(1, w.tread_loss + _dt * .006 * Smooth(3, 28, Abs(slip) + Abs(side)) * Min(1, relative));
                double plow = w.sink / radius;
                var grip = Traction(driven, layers, Max(0, -surfaceCut), slip, side, along, w.area, plow, load, cohesion, flow,
                    sand.Cover(center.X, center.Z), SandSimulation.Salt(center.X, center.Z), plane, w.tread_loss,
                    (contactNormal - plane).Dot(left), w.side_force, w.caught, berm, basis.Z, engine);
                double resistance = Resistance + .067 * wash.Mud;
                if (wash.Mud > 0)
                {
                    // Hardpack tires clog first. Retain crawl traction when
                    // crossing the lip and let a sliding axle break away.
                    double loss = wash.Mud * (_tread == 2 ? .41 : _tread == 1 && driven ? .25 : .31);
                    grip.X *= (float)(1 - loss * (.63 + .37 * Smooth(1, 9, Abs(slip))));
                    // A wheel braked past peak slip smears the saturated
                    // surface. The locked tread still pushes a mud wedge.
                    if (along * slip < 0)
                    {
                        double slide = Smooth(.12, .42, Abs(slip) / Max(2, Abs(along)));
                        // As rolling stops, dissipate less energy in cyclic
                        // tire deflection. Retain the depth-dependent plow term.
                        double smear = wash.Mud * slide;
                        grip.X *= (float)(1 - .55 * smear);
                        resistance -= (.035 + .049 * w.loose) * smear;
                    }
                    grip.Y *= (float)(1 - loss);
                }
                if (wash.Slick > 0) grip *= (float)(1 - .36 * wash.Slick);
                w.side_force = SideForce;
                BankLoad = Max(BankLoad, Wall * Min(1, relative));
                push = grip.X;
                double rolling = Clamp(along * 2, -1, 1) * load * resistance;
                var tire = fwd * (float)(push - rolling) + left * grip.Y;
                Force += n * (float)load + tire;
                double lever = radius * Mix(.53, 1, Min(1, Wall));
                Moment += leg.Cross(n * (float)load) + (leg - n * (float)lever).Cross(tire);
                w.shear = slip;
                w.slip = Abs(slip) + Abs(side) * 1.27;
                Skid = Max(Skid, Abs(side));
                w.lateral_slip = side;
                w.plow = Clamp((plow * 2.2 + .58 * w.loose) * load / _leg.Load, 0, 1.6);
                SandWork += w.plow * Smooth(.1, 3.8, Abs(_speed) + w.slip) / _wheels.Length;
                Pulse = Max(Pulse, Abs(load - w.force) / _leg.Load * .52 + Abs(rate) * .29);
                if (load > 0)
                {
                    double excavation = relative * Shear * (1 + .34 * wash.Mud) / w.area;
                    // A wide tire resting on the lips of a wet rut can
                    // still carry load even when its centre is clear.
                    // Only the part reaching the bed can move material.
                    if (wash.Depth > 0 && surfaceCut < -.09)
                    {
                        double clearance = w.hit.Y - sand.Height(w.hit.X, w.hit.Z);
                        excavation *= 1 - Smooth(0, .018, clearance);
                    }
                    w.roost = sand.Imprint(w.hit, old ? w.previous : w.hit, w.width * w.footprint,
                        excavation, w.slip, _dt, w.angle, radius, w.speed, new(fwd.X, fwd.Z),
                        slip, side, w.loose, strike, w.caught, w.sink, driven ? Powered(slip, along, clutchPressed) : 0,
                        _tread == 1 && w.front ? 3 : _tread);
                }
                if (driven) RutDepth = Max(RutDepth, -sand.Offset(w.hit.X, w.hit.Z));
                w.previous = w.hit;
            }
            else
            {
                w.sink = w.caught = w.side_force = w.loose = w.moisture = w.strike = 0;
                w.compression = -_leg.Sag;
                if (wash.Depth > 0)
                {
                    wet = Immersion(w, wash, position.Y + arm.Y + basis.Y.Y * w.compression, basis, lead, v, spin);
                    paddle = WaterLoad(w, wet, basis, arm, v, spin, out _);
                }
            }
            if (w.front && wet.Height > 0)
            {
                if (w.anchor.X < 0) rightWake = wet.Height;
                else leftWake = wet.Height;
            }
            Pickup(w, load);
            w.force = load;
            double previous = w.speed;
            w.speed = WheelSpeed(w.speed, engine * radius, push + paddle, radius, driven, brake);
            w.angle = Mathf.Wrap(w.angle + w.speed * _dt, -PI, PI);
            if (driven && !w.contact) Reaction -= WheelInertia * (w.speed - previous) / _dt;
        }
        if (Max(fore, aft) > position.Y - Com) Ford(basis, position, v, spin, fore, aft);
        Buoyed /= _mass * 9.81;
    }

    private WheelImmersion Immersion(Tire tire, Wash wash, double hubY, Basis basis, double lead,
        Vector3 velocity, Vector3 spin)
    {
        var axle = basis.X.Rotated(basis.Y, (float)tire.steer);
        var wet = WheelImmersion.Measure(wash.Depth, hubY, tire.radius, tire.width, !_quad, axle.Y, wash.Surface);
        if (tire.front || lead <= 0 || wet.Height <= 0 || _speed <= 0) return wet;
        var front = _wheels[tire.anchor.X < 0 ? 1 : 0];
        double transit = Wheelbase / _speed;
        double drift = velocity.Dot(basis.X) + .5 * spin.Dot(basis.Y) * (front.anchor.Z + tire.anchor.Z);
        double offset = front.anchor.X - tire.anchor.X - drift * transit;
        return wet.InWake(lead, front.width, tire.width, offset, transit);
    }

    // A tire can skim the water with the suspension at full extension.
    // Integrate fluid pressure at the same point used for the moment so
    // chassis rotation cannot turn dissipative drag into propulsion.
    // Returns the thrust of the tread, which loads the axle.
    private double WaterLoad(Tire tire, WheelImmersion wet, Basis basis, Vector3 arm,
        Vector3 velocity, Vector3 spin, out double lift)
    {
        lift = 0;
        if (wet.Height <= 0) return 0;
        var hub = arm + basis.Y * (float)tire.compression;
        var axle = basis.X.Rotated(basis.Y, (float)tire.steer);
        var lever = hub + Vector3.Up * (float)wet.Center;
        var motion = velocity + spin.Cross(lever);
        var left = new Vector3(axle.X, 0, axle.Z);
        left = left.LengthSquared() > .0001f ? left.Normalized() : Vector3.Right;
        var forward = left.Cross(Vector3.Up);
        var push = wet.Push(Skims[_kind], motion.Dot(forward), motion.Dot(left), motion.Y - _swell,
            tire.speed * tire.radius, _leg.Load);
        lift = push.Vertical + wet.Buoyancy;
        // A leaning tread throws the water to its low side.
        double across = push.Across + .6 * Max(0, push.Vertical) * basis.Y.Dot(left);
        var force = forward * (float)push.Along + left * (float)across + Vector3.Up * (float)lift;
        Force += force;
        // The rider sits back against the drag, so it cannot trip the machine.
        var moment = lever.Cross(force);
        double dive = lever.Y * push.Along * forward.Dot(basis.Z);
        Moment += moment - basis.X * (float)(.75 * Max(0, dive));
        Buoyed += lift;
        return push.Thrust;
    }
}
