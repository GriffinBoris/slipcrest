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

    // Rock, planks and concrete under a passage with a little dust on them.
    private static readonly Vector4 Paved = new(.06f, 0, 1, .5f);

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
            double raised = sand.Offset(x + ahead.X * i + span.X, z + ahead.Z * i + span.Z, center.Y);
            tread += raised > 0 ? raised * (1 - w.loose) : raised;
        }
        return surface + tread / Lugs;
    }

    private double Sidewall(SandSimulation sand, Tire w, Vector3 center, Vector3 left, double footprint,
        double speed, double planar, double slip, double surfaceCut)
    {
        // Every metre slid sideways digs the tire further in and every metre
        // rolled lets it climb out, so a slow slide bites as surely as a fast one.
        // A spinning tread keeps sweeping its own edge away.
        double across = speed * speed / Sqrt(speed * speed + slip * slip + .01) * Smooth(.2, 1, Abs(speed)) * _dt;
        double rolled = Sqrt(Max(0, planar * planar - speed * speed)) * _dt;
        double ridge = 0, berm = 0;
        if (across > 0)
        {
            var edge = center + left * Sign(speed) * (float)(w.width * footprint * .5 + .095);
            double floor = Min(.13, Max(0, -surfaceCut - .075));
            double bite = 1 - Smooth(6, 18, Abs(_speed));
            double bank = sand.Offset(edge.X, edge.Z, edge.Y);
            ridge = Smooth(.015, .136, bank + .84 * floor * bite);
            berm = Smooth(.015, .16, bank);
        }
        double pressure = .64 + .34 * w.loose + .52 * ridge;
        w.caught = (w.caught + across / .5 * pressure) / (1 + across / .5 + rolled / 1.3);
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
        _ahead = airDrag * v.LengthSquared();
        Buoyed = _held = _mire = 0;
        double leftWake = 0, rightWake = 0;
        double fore = double.NegativeInfinity, aft = fore;
        // Both wheels of an axle must see the bar where the last tick left it.
        double nose = _quad ? _wheels[0].compression - _wheels[1].compression : 0;
        double tail = _quad ? _wheels[2].compression - _wheels[3].compression : 0;
        foreach (var w in _wheels)
        {
            var arm = basis * w.anchor;
            var center = position + arm;
            var contactNormal = sand.Footing(center.X, center.Y, center.Z, out double surface);
            double floor = FloorAt(sand, w, center, surface, basis, footprint);
            var plane = sand.Support(center.X, center.Z, center.Y);
            var n = contactNormal.Lerp(plane, .69f).Normalized();
            double radius = w.radius;
            double gap = ((center.Y - floor) * n.Y - radius) / Max(.45, n.Dot(basis.Y));
            var wash = sand.Water(center.X, center.Z, floor);
            if (wash.Depth > 0)
            {
                if (Max(fore, aft) == double.NegativeInfinity) (_current, _face) = sand.WaterSurface(center.X, center.Z, wash);
                (_current.X, _current.Z) = (wash.Flow.X, wash.Flow.Y);
                _shear = new(wash.Shear.X, 0, wash.Shear.Y);
                if (w.front) fore = Max(fore, wash.Surface);
                else aft = Max(aft, wash.Surface);
            }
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
            var (wet, axle) = wash.Depth > 0 ? Immersion(w, wash, center.Y + basis.Y.Y * w.compression, basis, lead, v, spin) : default;
            var water = wet.Height > 0 ? WaterLoad(w, wet, axle, basis, arm, v, spin) : default;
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
                bool paved = sand.Under(center.X, center.Z, center.Y);
                double surfaceCut = paved ? 0 : sand.Offset(center.X, center.Z);
                double berm = Sidewall(sand, w, center, left, footprint, motion.Dot(left), motion.Slide(n).Length(),
                    w.speed * radius - motion.Dot(fwd), surfaceCut);
                double oldSink = w.sink;
                var layers = paved ? Paved : sand.TireLayers(center.X, center.Z, surfaceCut, wash);
                w.loose = layers.X;
                w.moisture = layers.Y;
                double cohesion = (double)layers.Y * layers.Z;
                double mud = Slurry(wash);
                w.sink = Sink(w, reach - w.compression, approach, cohesion, mud, wash.Bottom + surfaceCut, driven);
                // Hard rock supports a tire as soon as the overlying
                // sediment is exhausted, including in a refilled rut.
                if (w.sink - surfaceCut > TerrainField.ThinCover)
                    w.sink = Min(w.sink, paved ? TerrainField.ThinCover : sand.SupportDepth(center.X, center.Z, surfaceCut));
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
                // The leg carries both the ground and the water. A tire that rides
                // up on the water presses less and less on the bed and loses its
                // grip there as it goes.
                load = Carry(w, reach - bed, normalSpeed, up, (w.front ? nose : tail) * Sign(w.anchor.X), Cling(w, mud),
                    water, (motion - _current).Dot(_face));
                double strut = Strut - load * up - Float * basis.Y.Y;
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
                _mire += mud / _wheels.Length;
                var grip = Traction(driven, layers, Max(0, -surfaceCut), slip, side, along, w.area, plow, load, cohesion, flow, mud,
                    Bite(w, along, w.sink - surfaceCut, wash.Bottom),
                    paved ? 0 : sand.Cover(center.X, center.Z), paved ? 0 : sand.Salt(center.X, center.Z), plane, w.tread_loss,
                    (contactNormal - plane).Dot(left), w.side_force, w.caught, berm, basis.Z, engine);
                if (!paved) grip *= (float)sand.Grip(center.X, center.Z, wash);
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
                var mire = Mire(w, mud, along, side, load);
                tire += fwd * (float)mire.Ahead + left * (float)mire.Left;
                var body = n * (float)load + basis.Y * (float)strut + _face * (float)Float;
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
                        double clearance = w.hit.Y - sand.Height(w.hit.X, w.hit.Z, center.Y);
                        excavation *= 1 - Smooth(0, .018, clearance);
                    }
                    w.roost = sand.Imprint(w.hit, old ? w.previous : w.hit, w.width * w.footprint,
                        excavation, w.slip, _dt, w.angle, radius, w.speed, new(fwd.X, fwd.Z),
                        slip, side, w.loose, strike, w.caught, w.sink, driven ? Powered(slip, along, clutchPressed) : 0,
                        _tread == 1 && w.front ? 3 : _tread);
                }
                if (driven) RutDepth = Max(RutDepth, -sand.Offset(w.hit.X, w.hit.Z, center.Y));
                w.previous = w.hit;
            }
            else
            {
                w.sink = w.caught = w.side_force = w.loose = w.moisture = w.strike = 0;
                Carry(w, double.NegativeInfinity, motion.Y, 1, (w.front ? nose : tail) * Sign(w.anchor.X), 0, water, (motion - _current).Dot(_face));
                var leg = basis.Y * (float)(Strut - Float * basis.Y.Y) + _face * (float)Float;
                Force += leg;
                Moment += (arm + basis.Y * (float)w.compression).Cross(leg);
            }
            Buoyed += Float;
            if (w.front && wet.Height > 0)
            {
                if (w.anchor.X < 0) rightWake = wet.Height;
                else leftWake = wet.Height;
            }
            Pickup(w, load);
            w.force = load;
            double previous = w.speed;
            w.speed = WheelSpeed(w.speed, engine * radius, push + water.Thrust, radius, driven, brake);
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
        Drench(sand, basis, position, v, spin, fore, aft);
        Moment += basis * (Reaction - (basis.Transposed() * spin).Cross(_momentum));
        Buoyed /= _mass * 9.81;
    }

    // What of a tire is in the water that the one before it left, and which way its axle
    // points along the surface.
    private (WheelImmersion Wet, Vector3 Left) Immersion(Tire tire, Wash wash, double hubY, Basis basis, double lead,
        Vector3 velocity, Vector3 spin)
    {
        var axle = basis.X.Rotated(basis.Y, (float)tire.steer);
        var left = new Vector3(axle.X, 0, axle.Z);
        left = left.LengthSquared() > .0001f ? left.Normalized() : Vector3.Right;
        var wet = WheelImmersion.Measure(wash.Depth, hubY, tire.radius, tire.width, !_quad, axle.Y, wash.Surface);
        double speed = velocity.Dot(basis.Z);
        if (tire.front || lead <= 0 || wet.Height <= 0 || speed <= 0) return (wet, left);
        var front = _wheels[tire.anchor.X < 0 ? 1 : 0];
        double transit = Wheelbase / speed;
        double drift = velocity.Dot(basis.X) + .5 * spin.Dot(basis.Y) * (front.anchor.Z + tire.anchor.Z);
        double offset = front.anchor.X - tire.anchor.X - drift * transit;
        return (wet.InWake(lead, front.width, tire.width, offset, transit), left);
    }

    // The casing is pushed at the hub, the flank where it is wet and the lugs at the
    // foot of the tire. What lifts it goes through the leg. Water that a flank shoves
    // aside has to be set moving, so sliding holds a machine back as well.
    private WaterPush WaterLoad(Tire tire, in WheelImmersion wet, Vector3 left, Basis basis, Vector3 arm, Vector3 velocity, Vector3 spin)
    {
        var hub = arm + basis.Y * (float)tire.compression;
        var forward = left.Cross(Vector3.Up);
        var motion = velocity + spin.Cross(hub) - _current;
        double across = (motion + spin.Cross(Vector3.Up * (float)wet.Center)).Dot(left);
        var push = Stroke(tire, wet, motion.Dot(forward), across, -motion.Dot(_face) - tire.hop);
        var way = new Vector3(motion.X, 0, motion.Z).Normalized();
        var flank = left * (float)push.Across - way * (float)(.75 * Abs(push.Across));
        var thrust = forward * (float)push.Thrust;
        var force = flank + thrust - way * (float)push.Heap;
        Force += force;
        Moment += hub.Cross(force) + Vector3.Up.Cross(flank * (float)wet.Center - thrust * (float)tire.radius);
        _held -= force.Dot(basis.Z);
        return push;
    }

    // What the tire makes of the water. The casing folds under a blow and passes on
    // no more than two and a half times its load at rest, so whoever comes down hard
    // goes through the surface however fast they are. The lugs only find hold
    // in the water that this tire and all before it push along, and never more than
    // presses on the tire. No engine beats the drag with that.
    private WaterPush Stroke(Tire tire, in WheelImmersion wet, double along, double across, double sinking)
    {
        var push = wet.Push(along, across, sinking);
        double whole = Min(1, 2.5 * _rest / (push.Lift + push.Damping * Max(0, sinking)));
        double lift = whole * push.Lift, damping = whole * push.Damping;
        // The share of that water which the lugs throw behind them, more with paddles
        // and less with a hardpack tread.
        double lugs = _tread == 2 ? .5 : .8 + (_tread == 1 && !tire.front ? .15 * _paddle : 0);
        double hold = lugs * Min(Max(0, lift + damping * sinking), push.Heap + _ahead / (_quad ? 2 : 1));
        // A tenth of slip finds most of the hold, and the wheel gives way to it within
        // the tick. A wheel that stands still shovels nothing.
        double rim = tire.speed * tire.radius, over = rim - along;
        double slack = .1 * (Abs(along) + 1) + _dt * tire.radius * tire.radius / Flywheel(tire.front) * hold;
        double thrust = hold * over / Sqrt(over * over + slack * slack) * Min(1, Abs(rim) / (Abs(along) + .1));
        across = push.Across;
        if (tire.front)
        {
            _ahead += push.Heap;
            // Nobody can hold the bars against all of it. The front wheel turns aside.
            across /= 1 + Abs(across) / (.3 * _rest);
        }
        return new(push.Heap, across, lift, damping, thrust);
    }
}
