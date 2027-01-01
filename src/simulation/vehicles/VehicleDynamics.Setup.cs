using Godot;
using static System.Math;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    internal const double Gravity = 9.81;
    private readonly record struct Axle(double HalfTrack, double Radius, double Z, double Width);
    private readonly record struct Frame(double Weight, double Height, Vector3 Moment, Axle Front, Axle Rear,
        double Reach, double Radius, double Middle, double Rim, double Rotor, double Drag, double Nose, double FinalDrive, double Pressure);

    // Order is part of the ride, save and workshop formats. Distances are
    // in metres. The two wheels of a bike lie on the chassis centreline.
    // Height is how high the weight lies. Reach, Radius and Middle are the
    // capsule that meets stones, trees and other machines, which lies where
    // the body is, however low the weight sits in it. Drag is how hard the wind
    // holds the machine back and Nose how hard it presses on the front axle, in
    // newtons for each m²/s². The nose wing of a sprint car gives about .8.
    private static readonly Frame[] Frames =
    [
        new(184,.705,new(.37f,.36f,.186f),new(0,.347,.728,.142),new(0,.34,-.742,.167),
            .705,.335,.705,1.42,.016,.295,0,1,13),
        new(318,.59,new(.36f,.465f,.258f),new(.455,.328,.735,.228),new(.44,.328,-.545,.26),
            .515,.56,.59,2.16,.031,.422,0,1.005,8),
        new(600,.42,new(.82f,1.06f,.485f),new(.78,.365,1.22,.235),new(.795,.415,-1.3,.365),
            .94,.867,.585,4.3,.063,.586,.8,1.07,14),
        new(255,.535,new(.323f,.421f,.24f),new(.49,.272,.69,.185),new(.485,.28,-.6,.258),
            .535,.595,.535,1.37,.018,.369,0,.775,7),
        new(746,.56,new(1.04f,1.22f,.61f),new(.813,.391,1.27,.276),new(.81,.405,-1.3,.318),
            .775,.91,.683,5.08,.094,.691,.8,1.12,13),
        new(1950,.68,new(1.61f,2.03f,.84f),new(1.01,.477,1.53,.352),new(1.005,.477,-1.6,.365),
            1.241,1.109,.859,14.85,.206,.957,1.6,1.18,22)
    ];

    // One end of a machine. Sag is how far the springs settle under the weight
    // that end really carries, which sets its ride frequency, and Travel is the
    // bump travel left above that. Bump and Rebound are shares of critical
    // damping. Ramp is how much firmer spring and damper have grown at full bump.
    // Bar is the rate of the anti-roll bar as a share of the spring's. It is
    // negative where springs sit inboard of the tires and resist roll weakly.
    // Behind, that keeps the inside tire driving, in front it keeps it steering.
    private readonly record struct Leg(double Sag, double Travel, double Bump, double Rebound, double Ramp, double Bar);
    private static readonly (Leg Front, Leg Rear)[] Legs =
    [
        (new(.105,.167,.88,1,.3,0), new(.105,.162,1.05,.6,.9,0)),
        (new(.08,.14,.8,.62,1,0), new(.078,.146,.8,.8,1,-.12)),
        (new(.15,.22,.78,.62,.5,0), new(.19,.245,.9,.62,.7,-.25)),
        (new(.1,.135,.7,.65,1,.3), new(.105,.138,.7,.75,1,-.1)),
        (new(.14,.22,.95,.8,.8,0), new(.155,.227,1,.8,.8,-.4)),
        (new(.212,.315,.6,.3,1.2,-.3), new(.214,.315,.6,.3,1.2,-.35))
    ];

    // What each wheel carries on its own. Mass is hub, brake, wheel and tire, and
    // Flat how far that tire gives under the weight of the machine at rest.
    private readonly record struct Hub(double Mass, double Flat);
    private static readonly Hub[] Hubs =
    [
        new(16,.02), new(14,.016), new(24,.028), new(9,.014), new(32,.02), new(85,.036)
    ];

    private readonly record struct Motor(double Inertia, double Peak, double Pull, double Watts, double Ratio);
    private readonly record struct Map(double Pull, double Watts, double Ratio, double Rate);
    private static readonly Motor[] Motors =
    [
        new(1,645,1,1,1), new(1.27,578,1.17,.89,1.14), new(.82,726,.905,1.205,.906),
        new(1.14,545,1.31,1.19,1.033), new(.89,687,1.16,1.42,.947)
    ];
    private static readonly Map[] Maps =
    [
        new(1,1,1,7.4), new(.735,.735,1.08,3.7), new(1.18,1.24,.899,9.2),
        new(1.33,1.18,1.116,13.6), new(1.26,1.51,.908,11.1)
    ];

    private static double Select(int slot, double second, double third, double first = 1) =>
        slot switch { 1 => second, 2 => third, _ => first };

    private static readonly int[] PsiTrim = [0, 1, 2, 3, -3, -2, -1];
    private double _psi;
    internal int Kind => _kind;
    internal bool Quad => _quad;
    public int Tread { get; private set; }
    public double Footprint { get; private set; }
    public double ContactArea { get; private set; }
    public double Mass { get; private set; }
    public double Com { get; private set; }
    public Vector3 Inertia => Build * new Vector3(1, (float)Handlings[_kind].Swing, 1);
    // What the parts weigh around the centre. Swing slows slides and nothing else,
    // so a blow and a strap meet this.
    internal Vector3 Build { get; private set; }
    public double Wheelbase { get; private set; }
    public double BodyReach => Frames[_kind].Reach;
    public double BodyRadius => Frames[_kind].Radius;
    // From the weight to the middle of that capsule.
    private Vector3 Core => Orientation.Y * (float)(Frames[_kind].Middle - Com);
    internal Vector3 Middle => Position + Core;
    public double AirDrag { get; private set; }
    public double Downforce { get; private set; }
    public double Pull { get; set; }
    public double Watts { get; set; }
    public double Gearing { get; set; }
    public double ThrottleRate { get; private set; }
    // The mean corner of the machine, for the workshop and the rider's pose.
    // The solver reads the values of each wheel. Damping is critical here and
    // the two rates are the shares of it in bump and rebound.
    public double Sag { get; private set; }
    public double Travel { get; private set; }
    public double Stiffness { get; private set; }
    public double Damping { get; private set; }
    public int Induction { get; set; }
    public double Paddle { get; set; } = 1;
    public double Coupling { get; set; }
    public double BumpRate { get; private set; }
    public double ReboundRate { get; private set; }
    public bool Wear { get; set; }
    public bool Caged => _kind is 2 or 4 or 5;
    // Whether the engine comes with a turbo of its own.
    private bool Turbo => _kind == 4;
    internal ReadOnlySpan<Tire> Wheels => _wheels;

    public Godot.Collections.Array Setup(int kind, int tread, int motor, int power, int suspension,
        int pressure, double rated, double drawbar, double[] ratios)
    {
        _kind = kind;
        _quad = kind != 0;
        _ratios = ratios;
        Tread = tread;
        ref readonly var frame = ref Frames[kind];
        ref readonly var rotor = ref Motors[motor];
        ref readonly var map = ref Maps[power];

        Mass = frame.Weight;
        Com = frame.Height;
        AirDrag = frame.Drag;
        Downforce = frame.Nose;
        Build = frame.Moment * (float)Mass;
        EngineInertia = frame.Rotor * rotor.Inertia;
        WheelInertia = frame.Rim;
        TorquePeak = rotor.Peak;
        Pull = drawbar * rotor.Pull * map.Pull;
        Watts = rated * rotor.Watts * map.Watts;
        Gearing = frame.FinalDrive * rotor.Ratio * map.Ratio;
        ThrottleRate = map.Rate;

        _wheels = new Tire[_quad ? 4 : 2];
        _rest = Mass * Gravity / _wheels.Length;
        FitAxle(0, frame.Front);
        FitAxle(_wheels.Length / 2, frame.Rear);
        Footprint = Select(pressure, 1.14, .91);
        ContactArea = Select(pressure, 1.42, .78);
        _psi = frame.Pressure * Select(pressure, .74, 1.24);
        Inflate(0, 0);
        Wheelbase = (double)_wheels[0].anchor.Z - _wheels[^1].anchor.Z;
        ref readonly var legs = ref Legs[kind];
        Suspend(0, legs.Front, -frame.Rear.Z / Wheelbase, suspension);
        Suspend(_wheels.Length / 2, legs.Rear, frame.Front.Z / Wheelbase, suspension);
        Tire nose = _wheels[0], tail = _wheels[^1];
        Sag = (nose.sag + tail.sag) * .5;
        Travel = (nose.travel + tail.travel) * .5;
        Stiffness = (nose.spring + tail.spring) * .5;
        Damping = 2 * Sqrt(Stiffness * Mass / _wheels.Length);
        BumpRate = (nose.bump + tail.bump) * .5 / Damping;
        ReboundRate = (nose.rebound + tail.rebound) * .5 / Damping;
        Cage(BodyRadius, BodyReach, Com);

        var view = new Godot.Collections.Array();
        foreach (var wheel in _wheels) view.Add(wheel);
        return view;
    }

    private void FitAxle(int i, Axle axle)
    {
        _wheels[i] = Tire.Build(axle.HalfTrack, axle.Radius - Com, axle.Z, axle.Radius, axle.Width);
        if (axle.HalfTrack > 0)
            _wheels[i + 1] = Tire.Build(-axle.HalfTrack, axle.Radius - Com, axle.Z, axle.Radius, axle.Width);
    }

    // Each spring carries its own end's share of the weight at the drawn ride
    // height, so a change of rate changes the preload and never the stance.
    private void Suspend(int first, in Leg leg, double weight, int option)
    {
        int count = _wheels.Length / 2;
        double mass = Mass * weight / count, firm = Select(option, .88, 1.12);
        for (int i = first; i < first + count; i++)
        {
            var w = _wheels[i];
            w.sag = leg.Sag * Select(option, 1.21, .82);
            w.travel = leg.Travel * Select(option, 1.09, .935);
            w.spring = mass * Gravity / w.sag;
            double critical = 2 * Sqrt(w.spring * mass);
            w.bump = critical * leg.Bump * firm;
            w.rebound = critical * leg.Rebound * firm;
            w.ramp = leg.Ramp;
            w.bar = leg.Bar * w.spring;
        }
    }

    public void Equip(int induction, int drive, int diff, int bump, int rebound, int paddle, bool wear)
    {
        Induction = induction;
        double scale = Select(induction, 1.32, 1.21);
        Watts *= scale;
        Pull *= Sqrt(scale);
        Gearing *= Select(drive, 1.19, .854);
        Coupling = _quad ? Select(diff, 10, 68, 0) : 0;
        double closing = Select(bump, .82, 1.21), opening = Select(rebound, .79, 1.24);
        BumpRate *= closing;
        ReboundRate *= opening;
        foreach (var w in _wheels)
        {
            w.bump *= closing;
            w.rebound *= opening;
        }
        if (Tread == 1) Paddle = Select(paddle, .82, 1.25);
        Wear = wear;
    }

    public void Inflate(int front, int rear)
    {
        foreach (var w in _wheels)
        {
            w.psi = Max(3, _psi + PsiTrim[Clamp(w.front ? front : rear, 0, PsiTrim.Length - 1)]);
            double ratio = Clamp(_psi / w.psi, .68, 1.56);
            w.area = ContactArea * Pow(ratio, .78);
            w.footprint = Footprint * Pow(ratio, .31);
        }
    }
}
