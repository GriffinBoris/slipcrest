using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    // Friction of a tread on firm ground and on loose sand, and how much sand it
    // digs. Stock knobs, paddles behind and hardpack tires.
    private readonly record struct Compound(double Firm, double Sand, double Dig);
    private static readonly Compound[] Compounds = [new(1.5, 1.5, .6), new(1.4, 1.75, .86), new(1.6, 1.2, .49)];

    // Length of the footprint, and how far firm ground is sheared there before it
    // gives way, in metres.
    private const double Length = .24, Crust = .018;
    // The push of sand against a tire buried one radius deep, as a share of its
    // load. Sand weighs on sand, so it grows with the square of the depth.
    private const double Plowing = 2.5;
    // Kilograms in a cubic metre of sand, and how fast it falls back into the hole
    // of a wheel that spins on the spot, in m/s.
    private const double Density = 1600, Slump = .5;
    // How fast a tread runs at most, ahead and back, in m/s.
    internal const double Fastest = 75, Backwards = 15;

    // How the springs of wheels in the air push the frame as they stretch.
    private Vector3 _hanging;

    // The way a hub goes as its spring gives. Behind, the arms climb towards the frame, so
    // there it swings back a little as it comes up.
    private Vector3 Path(Tire w) => w.front ? Orientation.Y : Orientation.Y - Orientation.Z * (float)Handlings[_kind].Arms;

    private void Roll(SandSimulation sand, double torque)
    {
        ref readonly var handling = ref Handlings[_kind];
        var basis = Orientation;
        if (Coupling > 0)
        {
            var (l, r) = (_wheels[^2], _wheels[^1]);
            double exchange = (l.speed - r.speed) * .5 * (1 - Exp(-Coupling * _dt));
            l.speed -= exchange;
            r.speed += exchange;
        }
        Force = Vector3.Down * (float)(Mass * Gravity) - Velocity * Velocity.Length() * (float)AirDrag;
        Moment = Surface = _hanging = default;
        Contacts = Fronts = 0;
        RutDepth = LandingSpeed = SandWork = BankLoad = Pulse = _excavation = 0;
        _ahead = AirDrag * Velocity.LengthSquared();
        Buoyed = _held = _mire = 0;
        double leftWake = 0, rightWake = 0, fore = double.NegativeInfinity, aft = fore;
        // Both wheels of an axle must see the bar where the last tick left it.
        double nose = _quad ? _wheels[0].compression - _wheels[1].compression : 0;
        double tail = _quad ? _wheels[2].compression - _wheels[3].compression : 0;
        double dive = _quad ? .25 * (_wheels[0].compression + _wheels[1].compression - _wheels[2].compression - _wheels[3].compression) : 0;
        // The order is significant. A trailing wheel rolls over what the leading
        // one left behind in this very tick.
        foreach (var w in _wheels)
        {
            double radius = w.radius, stay = (w.bar + handling.Brace * w.spring) * ((w.front ? nose : tail) * Sign(w.anchor.X))
                + handling.Level * w.spring * (w.front ? dive : -dive);
            var arm = basis * w.anchor;
            var center = Position + arm;
            var footing = sand.Footing(center.X, center.Y, center.Z, out double surface);
            double floor = FloorAt(sand, w, center, surface);
            var plane = sand.Support(center.X, center.Z, center.Y);
            var n = footing.Lerp(plane, .69f).Normalized();
            double up = n.Dot(basis.Y), laid = Abs(basis.X.Dot(n));
            // Laid over further than anyone rides, a wheel comes down on the edge of its tread.
            double stands = Mix(radius * Sqrt(Max(0, 1 - laid * laid)) + w.width * .5 * laid, radius, Smooth(.18, .45, up));
            double gap = ((center.Y - floor) * n.Y - stands) / Max(.45, up);
            var wash = sand.Water(center.X, center.Z, floor);
            if (wash.Depth > 0)
            {
                if (Max(fore, aft) == double.NegativeInfinity) (_current, _face) = sand.WaterSurface(center.X, center.Z, wash);
                (_current.X, _current.Z) = (wash.Flow.X, wash.Flow.Y);
                _shear = new(wash.Shear.X, 0, wash.Shear.Y);
                if (w.front) fore = Max(fore, wash.Surface);
                else aft = Max(aft, wash.Surface);
            }
            var hub = arm + basis.Y * (float)w.compression;
            // Wheels swing sideways under a machine that leans into its turns. They do not scrub.
            var motion = Velocity + (handling.Hold > 0 ? Spin - basis.Z * Spin.Dot(basis.Z) : Spin).Cross(hub);
            var falling = Velocity + Spin.Cross(hub);
            double reach = Hubs[_kind].Flat * w.area - gap, approach = falling.Dot(n) + w.hop * up;
            bool old = w.contact;
            w.contact = up > .18 && reach - w.compression > Min(0, approach * _dt);
            w.steer = (w.front ? Steer : 0) + (Wear ? .042 * w.bend * Sign(_quad ? w.anchor.X : w.anchor.Z) : 0);
            var (wet, axle) = wash.Depth > 0
                ? Immersion(w, wash, center.Y + basis.Y.Y * w.compression, w.anchor.X < 0 ? rightWake : leftWake)
                : default;
            var water = wet.Height > 0 ? WaterLoad(w, wet, axle) : default;
            if (w.front && w.anchor.X < 0) rightWake = wet.Height;
            else if (w.front) leftWake = wet.Height;

            double share = Share(w), drive = torque * share;
            // What a driven front wheel throws back, the rear ones no longer find.
            if (w.front && share > 0) _ahead -= water.Thrust;
            double brake = w.front ? handling.Front * _pedal * (1 - handling.Ease * Abs(BarInput))
                : handling.Rear * _pedal + handling.Lever * _lever * (1 + _cut * Sign(w.anchor.X));
            w.roost = default;
            w.slip = w.shear = w.plow = w.lateral_slip = 0;
            w.strike = Max(0, w.strike - _dt * 7);
            if (!w.contact)
            {
                w.sink = w.caught = w.loose = w.moisture = w.strike = 0;
                w.stand = default;
                Carry(w, double.NegativeInfinity, falling.Y, 1, stay, 0, water, (falling - _current).Dot(_face));
                var spring = basis.Y * (float)(_strut - _float * basis.Y.Y);
                var leg = spring + _face * (float)_float;
                Force += leg;
                _hanging += spring;
                Moment += hub.Cross(leg);
                Grip(w, 0, 0, Crust, 0, 0, 0, default, default, drive - water.Thrust * radius, brake);
            }
            else
            {
                ++Contacts;
                if (w.front) ++Fronts;
                Surface += n;
                var fwd = basis.Z.Rotated(basis.Y, (float)w.steer).Slide(n).Normalized();
                var left = n.Cross(fwd);
                double along = motion.Dot(fwd), side = motion.Dot(left);
                bool paved = sand.Under(center.X, center.Z, center.Y);
                double cut = paved ? 0 : sand.Offset(center.X, center.Z);
                double berm = Sidewall(sand, w, center, left, side, Sqrt(along * along + side * side),
                    w.speed * radius - along, cut);
                var layers = paved ? Paved : sand.TireLayers(center.X, center.Z, cut, wash);
                w.loose = layers.X;
                w.moisture = layers.Y;
                double before = w.sink, mud = Slurry(wash);
                w.sink = Sink(w, reach - w.compression, approach, (double)layers.Y * layers.Z, mud, wash.Bottom + cut);
                // Rock carries a tire as soon as the sand over it is spent.
                if (w.sink - cut > TerrainField.ThinCover)
                    w.sink = Min(w.sink, paved ? TerrainField.ThinCover : sand.SupportDepth(center.X, center.Z, cut));
                double bed = w.sink / Max(.65, up), deep = w.sink / radius;
                // Short waves in soft sand pass through the footprint faster than the
                // leg can follow, and a tire shears off the lip of its own cut. Neither
                // may act as a ramp, or the machine skips across the sand.
                double flow = Shearing(layers.X, layers.W);
                double blur = flow * Max(Smooth(.5, 3, Abs(side)), Smooth(5, 14, Abs(_speed)));
                blur = Max(blur, .83 * wash.Mud * Smooth(2, 9, Abs(_speed)));
                double closing = falling.Dot(n.Lerp(plane, (float)blur).Normalized());
                double strike = Smooth(2, 8, -approach);
                w.strike = Max(w.strike, strike);
                LandingSpeed = Max(LandingSpeed, -closing);
                double load = Carry(w, reach - bed, closing, up, stay, Cling(w, mud), water, (falling - _current).Dot(_face));
                hub = arm + basis.Y * (float)w.compression;
                w.hit = center - n * (float)stands - basis.Y * (float)(gap + bed);

                ref readonly var tread = ref Compounds[Tread == 1 && w.front ? 0 : Tread];
                double scoop = tread.Dig * (Tread == 1 && !w.front ? Paddle : 1);
                double dry = Mix(tread.Firm, tread.Sand, flow), hold = Mix(dry, Bite(w, along, w.sink - cut, wash.Bottom), mud);
                double friction = hold * (1 - .2 * w.tread_loss);
                if (!paved) friction *= sand.Grip(center.X, center.Z, wash);
                double edge = w.front ? handling.Edge : Mix(handling.Tail, handling.Loose, _lever);
                // An axle that comes up on one side stands on the outer edge of a tire, and that
                // slides. How far the body leans on its springs is no matter, nor how steep the rut
                // is that the tire cuts itself. With that in it, a slide let go and bit by turns.
                if (handling.Fold > 0)
                {
                    double leant = basis.X.Dot(plane) + (w.front ? nose : tail) / (2 * Abs(w.anchor.X));
                    edge *= Exp(-handling.Fold * leant * leant);
                }
                // Spinning, a buried tread throws the sand it stands in behind it.
                double shovel = .5 * Density * w.width * w.sink * scoop * (.3 + .7 * flow) * (1 - .8 * mud) * Min(1, load / _rest);
                // Lugs that reach the ground under the mud push ahead. Across, the film decides.
                var grip = Grip(w, Purchase(load) * friction, edge * Mix(dry, Film, mud) / hold, Mix(Crust, handling.Give, flow), shovel,
                    along, side, fwd, left, drive - water.Thrust * radius, brake);
                // A buried tire has to shove the sand out of its way, with its
                // whole flank when it slides across and with its narrow face ahead.
                // Thin mud, as in a wet wood, only lies on top. Thick mud takes its place.
                double pace = Sqrt(along * along + side * side + .25), grains = 1 - mud * wash.Mud;
                double across = (Plowing * deep * deep * grains + .2 * berm) * side / pace * edge;
                double ahead = (.04 + .42 * Sqrt(deep) * flow * grains) * Clamp(along * 2, -1, 1);
                var mire = Mire(w, mud, along, side, Min(load, w.spring * w.sag));
                var tire = fwd * (float)(grip.X - Purchase(load) * ahead + mire.Ahead)
                    + left * (float)(grip.Y - Purchase(load) * across + mire.Left);
                // The wind presses on a nose that is down at the ground, and the tires under it feel that.
                double wind = w.front ? .5 * Downforce * Velocity.LengthSquared() * Min(1, load / _rest) : 0;
                // What of the push points along its path the hub takes, and the arms hand it on to the frame.
                double climb = tire.Dot(Path(w) - basis.Y);
                w.hop += climb * _dt / Hubs[_kind].Mass;
                var body = n * (float)(load - wind) + basis.Y * (float)(_strut - climb - load * up - _float * basis.Y.Y) + _face * (float)_float;
                Force += body + tire;
                Moment += hub.Cross(body) + (hub - n * (float)stands).Cross(tire);

                double slip = w.speed * radius - along, relative = load / _rest;
                // The way from the last contact to this one was made under both loads.
                double borne = .5 * (relative + w.force / _rest);
                Read(w, slip, side, deep, mud, relative, borne, flow, (w.sink - before) / _dt, load);
                if (load > 0)
                {
                    double dig = borne * scoop * (1 + .34 * wash.Mud) / w.area;
                    if (wash.Depth > 0 && cut < -.09)
                        dig *= 1 - Smooth(0, .018, w.hit.Y - sand.Height(w.hit.X, w.hit.Z, center.Y));
                    double thrown = share <= 0 || ClutchPressed || slip * Throttle <= 0 ? 0
                        : Abs(Throttle) * (.32 + .68 * Smooth(.08, .8, Abs(slip) / Max(.1, Abs(slip) + Abs(along))));
                    w.roost = sand.Imprint(w.hit, old ? w.previous : w.hit, w.width * w.footprint, dig, w.slip, _dt,
                        w.angle, radius, w.speed, new(fwd.X, fwd.Z), slip, side, w.loose, strike, w.caught, w.sink,
                        thrown, Tread == 1 && w.front ? 3 : Tread);
                }
                if (!w.front) RutDepth = Max(RutDepth, -sand.Offset(w.hit.X, w.hit.Z, center.Y));
                w.previous = w.hit;
                w.force = load;
            }
            if (!w.contact) w.force = 0;
            Buoyed += _float;
            Pickup(w, w.force);
            w.angle = Mathf.Wrap(w.angle + w.speed * _dt, -PI, PI);
        }
        // Only a wheel that spins in a hole and gets nowhere digs itself in.
        _excavation *= Smooth(.085, .4, RutDepth) * (1 - Smooth(.25, 1.8, Abs(_speed)));
        _draft = Max(fore, aft) - Position.Y + Com;
        if (Max(fore, aft) > Position.Y - Com) Ford(fore, aft);
        Drench(sand, fore, aft);
        Buoyed /= Mass * Gravity;
    }

    // The tread shears the ground it stands on, and once that has given way it
    // slides (Janosi and Hanamoto). What a rolling wheel has sheared it leaves
    // behind, a stopped one keeps. Thrust, braking and side grip are one force
    // against one slip, so none of them comes for free. Edge makes the circle of
    // that force an ellipse. What the knobs throw pushes too, but they take about
    // a third of the sand in front of them and find no more than the wheel rolls
    // over or falls in. Wheel and ground settle within the tick. Returns the push
    // ahead and to the left.
    private Vector2 Grip(Tire w, double hold, double edge, double give, double shovel, double along, double side, Vector3 fwd, Vector3 left,
        double torque, double brake)
    {
        double rim = w.speed * w.radius, mass = Flywheel(w.front) / (w.radius * w.radius);
        double thrown = shovel * (rim - along) * Min(Min(Abs(rim - along), Abs(rim)), 3 * (Abs(along) + Slump));
        double kept = 1 / (1 + Abs(rim) * _dt / Length);
        // Rubber damps what little it moves on the spot.
        double lag = kept * _dt + .03 / (1 + along * along + side * side);
        double x = kept * w.stand.Dot(fwd), y = kept * w.stand.Dot(left), across = edge * (y + lag * side);
        double stiff = hold / (give + Hypot(x + lag * (along - rim), across)), inertia = mass + _dt * stiff * lag;
        rim = (mass * rim + _dt * (torque / w.radius - thrown + stiff * (x + lag * along))) / inertia;
        rim = Mathf.MoveToward(rim, 0, _dt * brake / w.radius / inertia);
        w.speed = Clamp(rim, -Backwards, Fastest) / w.radius;
        w.stand = (fwd * (float)(x + kept * _dt * (along - rim)) + left * (float)(y + kept * _dt * side)).LimitLength(.5f);
        double ahead = x + lag * (along - rim), push = hold / (give + Hypot(ahead, across));
        return new((float)(thrown - ahead * push), (float)(-across * push * edge));
    }
    private static double Hypot(double a, double b) => Sqrt(a * a + b * b);

    // What the eye, the ear and the hands get to know about a tire.
    private void Read(Tire w, double slip, double side, double deep, double mud, double relative, double borne,
        double flow, double sinking, double load)
    {
        w.shear = slip;
        w.lateral_slip = side;
        w.slip = Abs(slip) + Abs(side) * 1.27;
        w.sidewall = Mix(w.sidewall, Clamp(side * .22, -1, 1) * Min(1, relative), 1 - Exp(-_dt * 19));
        w.plow = Clamp((deep * 2.2 + .58 * w.loose) * relative, 0, 1.6);
        if (Wear) w.tread_loss = Min(1, w.tread_loss + _dt * .006 * Smooth(3, 28, Abs(slip) + Abs(side)) * Min(1, relative));
        _mire += mud / _wheels.Length;
        BankLoad = Max(BankLoad, w.caught * Smooth(1.25, 12, Abs(side)) * (.4 + .6 * flow) * (1 - .6 * mud) * Min(1, borne));
        SandWork += w.plow * Smooth(.1, 3.8, Abs(_speed) + w.slip) / _wheels.Length;
        Pulse = Max(Pulse, Abs(load - w.force) / _rest * .52 + Abs(sinking) * .29);
        if (!w.front) _excavation = Max(_excavation, Smooth(3, 18, Abs(slip)) / Sqrt(w.area));
    }
}
