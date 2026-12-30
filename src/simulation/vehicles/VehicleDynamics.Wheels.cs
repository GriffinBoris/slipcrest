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
    // What wheels off the ground do to the body, in its own frame. Momentum is
    // their spin along the axles and Reaction the torque of changing it.
    public Vector3 Reaction { get; private set; }
    private Vector3 _momentum;
    public double RutDepth { get; set; }
    public double Dust { get; set; }
    public double Skid { get; set; }
    public double SandWork { get; private set; }
    public double Pulse { get; private set; }

    // The mean depth of the mud under the tires in this tick, from 0 to 1.
    private double _mire;

    private double FloorAt(SandSimulation sand, Tire w, Vector3 center, double surface, Basis basis, double footprint)
    {
        double x = center.X, z = center.Z;
        // A tire bridges whatever is smaller than its own footprint, such as the
        // lug marks of the wheel before it. The bed behind the axle is its own
        // cut and says nothing about what comes.
        const int Lugs = 6;
        var ahead = basis.Z * (float)(w.radius * .7 / Lugs * Sign(_speed));
        var span = basis.X * (float)(w.width * footprint * .3);
        double tread = 0;
        for (int i = 0; i < Lugs; i++, span = -span)
        {
            // Sand thrown up in a ridge is loose all through and falls away
            // under the tire that crosses it.
            double raised = sand.Offset(x + ahead.X * i + span.X, z + ahead.Z * i + span.Z);
            tread += raised > 0 ? raised * (1 - w.loose) : raised;
        }
        return surface + tread / Lugs;
    }

    private double Sidewall(SandSimulation sand, Tire w, Vector3 center, Vector3 left, double footprint,
        double speed, double planar, double surfaceCut)
    {
        // A tire has to be driven sideways for a while before it is dug in, so
        // a quick slide skims and one held too long trips.
        double cut = Smooth(.09, .65, Abs(speed) / Max(1, planar)) * Smooth(1.25, 12, Abs(speed));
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
        w.caught = Mix(w.caught, pressure, 1 - Exp(-_dt * (cut > 0 ? 11 - 5.5 * w.loose : 7)));
        return berm;
    }

    // A locked tire stands on the spot it bit into. It gives a few centimetres
    // like a spring and slides once it is pushed harder than friction holds.
    // Driven against the brake it digs in behind a wedge of sand and holds more.
    private Vector3 Stand(Tire w, Vector3 sliding, Vector3 motion, Vector3 normal)
    {
        double still = 1 - Smooth(1.5, 3, motion.Length());
        // After a hop the old spot no longer counts.
        if (still <= 0 || Budget <= 0 || w.stand.DistanceSquaredTo(w.hit) > .01f)
        {
            w.stand = w.hit;
            return sliding;
        }
        const double Give = .03;
        double limit = Budget * (1 + .7 * FrontHold);
        var back = (w.stand - w.hit).Slide(normal) * (float)(limit / Give);
        var hold = (back - motion * (float)(2 * limit)).LimitLength((float)limit);
        w.stand = w.hit + back.LimitLength((float)limit) * (float)(Give / limit);
        return sliding.Lerp(hold, (float)still);
    }

    // Keep track of the hole under the driven wheels. Whoever spins in one and
    // gets nowhere is stuck. A front brake held on purpose digs for a while
    // first, and settling into the hole does not count as leaving it.
    private void ReadHole()
    {
        double pace = new Vector2(Velocity.X, Velocity.Z).Length();
        Digging = FrontHold > .3 && Grounded && Abs(_wheels[^1].speed) * _wheels[^1].radius > 3 && pace < 2.3;
        double deep = Smooth(.08, .4, RutDepth) * (1 - Smooth(1, 4, pace));
        Dug = Mix(Dug, deep, 1 - Exp(-_dt * 4));
        BogLevel = Clamp(BogLevel + _dt * (Excavation * Mix(.3, .085, FrontHold) - Min(2.4, Max(0, pace - .15) * 1.64)), 0, 1);
        Bogged = BogLevel > (Bogged ? .53 : .90);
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
            double pressure = Clamp(load / _rest, 0, 1.4);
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
        Reaction = _momentum = default;
        RutDepth = LandingSpeed = SandWork = BankLoad = Skid = Pulse = 0;
        Dust = dust;
        Buoyed = _mire = 0;
        double leftWake = 0, rightWake = 0;
        double fore = double.NegativeInfinity, aft = fore;
        _swell = 0;
        // Both wheels of an axle must see the bar where the last tick left it.
        double nose = _quad ? _wheels[0].compression - _wheels[1].compression : 0;
        double tail = _quad ? _wheels[2].compression - _wheels[3].compression : 0;
        foreach (var w in _wheels)
        {
            var arm = basis * w.anchor;
            var center = position + arm;
            var contactNormal = sand.Footing(center.X, center.Z, out double surface);
            double floor = FloorAt(sand, w, center, surface, basis, footprint);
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
            var motion = v + spin.Cross(arm + basis.Y * (float)w.compression);
            double up = n.Dot(basis.Y);
            double reach = Hubs[_kind].Flat * w.area - gap;
            double approach = motion.Dot(n) + w.hop * up;
            w.contact = up > .18 && reach - w.compression > Min(0, approach * _dt);
            var turned = Vector3.Right.Rotated(Vector3.Up, (float)w.steer);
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
                w.sink = Sink(w, reach - w.compression, approach, cohesion, surfaceCut, driven);
                // Hard rock supports a tire as soon as the overlying
                // sediment is exhausted, including in a refilled rut.
                if (w.sink - surfaceCut > TerrainField.ThinCover)
                    w.sink = Min(w.sink, sand.SupportDepth(center.X, center.Z, surfaceCut));
                double bed = w.sink / Max(.65, up);
                var leg = arm + basis.Y * (float)w.compression;
                var surfaceV = motion;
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
                double strike = Smooth(2, 8, -approach);
                w.strike = Max(w.strike, strike);
                LandingSpeed = Max(LandingSpeed, -normalSpeed);
                load = Carry(w, reach - bed, normalSpeed, up, (w.front ? nose : tail) * Sign(w.anchor.X));
                double strut = Strut - load * up;
                if (wash.Depth > 0)
                {
                    wet = Immersion(w, wash, position.Y + leg.Y, basis, lead, v, spin);
                    // The spring carries both the ground and the water. Only
                    // the part of that load borne by the bed makes grip, so a
                    // tire that rides up on the water lets go of the ground.
                    paddle = WaterLoad(w, wet, basis, arm, v, spin, out double lift);
                    double bedded = Max(0, load - Max(0, lift) * n.Y);
                    strut += (load - bedded) * (up - 1);
                    load = bedded;
                }
                w.bend = Bend;
                w.hit = center - n * (float)radius - basis.Y * (float)(gap + bed);
                Surface += n;
                double along = surfaceV.Dot(fwd), side = surfaceV.Dot(left), slip = w.speed * radius - along;
                double relative = load / _rest;
                // The way from the last contact to this one was made under both loads.
                double borne = .5 * (relative + w.force / _rest);
                double carcass = Clamp(side * .22, -1, 1) * Min(1, relative);
                w.sidewall = Mix(w.sidewall, carcass, 1 - Exp(-_dt * 19));
                if (_wear)
                    w.tread_loss = Min(1, w.tread_loss + _dt * .006 * Smooth(3, 28, Abs(slip) + Abs(side)) * Min(1, relative));
                double plow = w.sink / radius;
                double mud = Slurry(wash);
                _mire += mud / _wheels.Length;
                var grip = Traction(driven, layers, Max(0, -surfaceCut), slip, side, along, w.area, plow, load, cohesion, flow, mud,
                    sand.Cover(center.X, center.Z), SandSimulation.Salt(center.X, center.Z), plane, w.tread_loss,
                    (contactNormal - plane).Dot(left), w.side_force, w.caught, berm, basis.Z, engine);
                if (wash.Slick > 0) grip *= (float)(1 - .36 * wash.Slick);
                w.side_force = SideForce;
                BankLoad = Max(BankLoad, Wall * Min(1, borne));
                push = grip.X;
                double rolling = Clamp(along * 2, -1, 1) * Purchase(load) * Resistance;
                var tire = fwd * (float)(push - rolling) + left * grip.Y;
                if (w.speed == 0 && Brake + _drift > .1)
                {
                    tire = Stand(w, tire, surfaceV.Slide(n), n);
                    push = tire.Dot(fwd) + rolling;
                }
                else w.stand = w.hit;
                var body = n * (float)load + basis.Y * (float)strut;
                Force += body + tire;
                double lever = radius * Mix(.53, 1, Min(1, Wall));
                Moment += leg.Cross(body) + (leg - n * (float)lever).Cross(tire);
                w.shear = slip;
                w.slip = Abs(slip) + Abs(side) * 1.27;
                Skid = Max(Skid, Abs(side));
                w.lateral_slip = side;
                w.plow = Clamp((plow * 2.2 + .58 * w.loose) * load / _rest, 0, 1.6);
                SandWork += w.plow * Smooth(.1, 3.8, Abs(_speed) + w.slip) / _wheels.Length;
                Pulse = Max(Pulse, Abs(load - w.force) / _rest * .52 + Abs(rate) * .29);
                if (load > 0)
                {
                    double excavation = borne * Shear * (1 + .34 * wash.Mud) / w.area;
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
                Carry(w, double.NegativeInfinity, 0, 1, (w.front ? nose : tail) * Sign(w.anchor.X));
                var leg = basis.Y * (float)Strut;
                Force += leg;
                Moment += (arm + basis.Y * (float)w.compression).Cross(leg);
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
            if (!w.contact)
            {
                var hub = Vector3.Right.Rotated(Vector3.Up, (float)w.steer);
                double wheel = Flywheel(w.front) * Airtimes[_kind].Rim;
                _momentum += hub * (float)(wheel * w.speed);
                Reaction -= (hub * (float)w.speed - turned * (float)previous) * (float)(wheel / _dt);
            }
        }
        _draft = Max(fore, aft) - position.Y + Com;
        if (Max(fore, aft) > position.Y - Com) Ford(basis, position, v, spin, fore, aft);
        Moment += basis * (Reaction - (basis.Transposed() * spin).Cross(_momentum));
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
            tire.speed * tire.radius, _rest);
        lift = push.Vertical + wet.Buoyancy;
        // A leaning tread throws the water to its low side.
        double across = push.Across + .6 * Max(0, push.Vertical) * basis.Y.Dot(left);
        var force = forward * (float)push.Along + left * (float)across + Vector3.Up * (float)lift;
        Force += force;
        Moment += Braced(lever, force, basis);
        Buoyed += lift;
        return push.Thrust;
    }
}
