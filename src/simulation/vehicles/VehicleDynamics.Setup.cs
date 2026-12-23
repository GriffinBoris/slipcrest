using Godot;
using static System.Math;

namespace Slipcrest.Simulation.Vehicles;

public partial class VehicleDynamics
{
    internal const double Gravity = 9.81;
    private readonly record struct Axle(double HalfTrack, double Radius, double Z, double Width);
    private readonly record struct Frame(double Weight, double Height, Vector3 Moment, Axle Front, Axle Rear,
        double Reach, double Radius, double Rim, double Rotor, double Drag, double FinalDrive,
        double Sag, double Travel, double Pressure);

    // Order is part of the ride, save and workshop formats. Distances are
    // in metres. The two wheels of a bike lie on the chassis centreline.
    private static readonly Frame[] Frames =
    [
        new(184,.705,new(.37f,.36f,.186f),new(0,.347,.728,.142),new(0,.34,-.742,.167),
            .705,.335,1.42,.016,.295,1,.115,.162,13),
        new(318,.59,new(.36f,.465f,.258f),new(.455,.328,.735,.228),new(.44,.328,-.545,.26),
            .515,.56,2.16,.031,.422,1.005,.095,.146,8),
        new(535,.585,new(.82f,1.06f,.485f),new(.78,.365,1.18,.235),new(.795,.415,-1.06,.365),
            .94,.867,4.3,.063,.586,1.07,.17,.245,14),
        new(255,.535,new(.323f,.421f,.24f),new(.49,.272,.69,.185),new(.485,.28,-.6,.258),
            .535,.595,1.37,.018,.369,.775,.109,.138,7),
        new(746,.683,new(1.04f,1.22f,.61f),new(.813,.391,1.27,.276),new(.81,.405,-1.22,.318),
            .775,.91,5.08,.094,.691,1.12,.174,.227,13),
        new(1950,.859,new(1.61f,2.03f,.84f),new(1.01,.477,1.53,.352),new(1.005,.477,-1.6,.365),
            1.241,1.109,14.85,.206,.957,1.18,.212,.315,22)
    ];

    private readonly record struct Motor(double Inertia, double Peak, double Pull, double Watts, double Ratio);
    private readonly record struct Map(double Pull, double Watts, double Ratio, double Rate, double Slip);
    private static readonly Motor[] Motors =
    [
        new(1,645,1,1,1), new(1.27,578,1.17,.89,1.14), new(.82,726,.905,1.205,.906),
        new(1.14,545,1.31,1.19,1.033), new(.89,687,1.16,1.42,.947)
    ];
    private static readonly Map[] Maps =
    [
        new(1,1,1,7.4,5.52), new(.735,.735,1.08,3.7,3.44), new(1.18,1.24,.899,9.2,4.12),
        new(1.33,1.18,1.116,13.6,2.93), new(1.26,1.51,.908,11.1,4.57)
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
    public Vector3 Inertia { get; private set; }
    public double Wheelbase { get; private set; }
    public double BodyReach => Frames[_kind].Reach;
    public double BodyRadius => Frames[_kind].Radius;
    public double AirDrag { get; private set; }
    public double Pull { get; set; }
    public double Watts { get; set; }
    public double Gearing { get; set; }
    public double ThrottleRate { get; private set; }
    public double Sag { get; private set; }
    public double Travel { get; private set; }
    public double Stiffness { get; private set; }
    public double Damping { get; private set; }
    public int Induction { get; set; }
    public double Paddle { get; set; } = 1;
    public double Coupling { get; set; }
    public double BumpRate { get; set; } = 1;
    public double ReboundRate { get; set; } = 1;
    public bool Wear { get => _wear; set => _wear = value; }
    public bool Caged => _kind is 2 or 4 or 5;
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
        Inertia = frame.Moment * (float)Mass;
        EngineInertia = frame.Rotor * rotor.Inertia;
        WheelInertia = frame.Rim;
        TorquePeak = rotor.Peak;
        Pull = drawbar * rotor.Pull * map.Pull;
        Watts = rated * rotor.Watts * map.Watts;
        Gearing = frame.FinalDrive * rotor.Ratio * map.Ratio;
        ThrottleRate = map.Rate;
        LaunchSlip = map.Slip;

        _wheels = new Tire[_quad ? 4 : 2];
        FitAxle(0, frame.Front);
        FitAxle(_wheels.Length / 2, frame.Rear);
        Footprint = Select(pressure, 1.14, .91);
        ContactArea = Select(pressure, 1.42, .78);
        _psi = frame.Pressure * Select(pressure, .74, 1.24);
        Inflate(0, 0);
        Wheelbase = (double)_wheels[0].anchor.Z - _wheels[^1].anchor.Z;
        // Change preload with the spring rate to preserve ride height.
        double share = Mass / _wheels.Length;
        Sag = frame.Sag * Select(suspension, 1.21, .82);
        Travel = frame.Travel * Select(suspension, 1.09, .935);
        Stiffness = share * Gravity / Sag;
        Damping = Select(suspension, 1.29, 1.64, 1.46) * Sqrt(Stiffness * share);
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

    public void Equip(int induction, int drive, int diff, int bump, int rebound, int paddle, bool wear)
    {
        Induction = induction;
        double scale = Select(induction, 1.32, 1.21);
        Watts *= scale;
        Pull *= Sqrt(scale);
        Gearing *= Select(drive, 1.19, .854);
        Coupling = _quad ? Select(diff, 10, 68, 0) : 0;
        BumpRate = Select(bump, .82, 1.21);
        ReboundRate = Select(rebound, .79, 1.24);
        if (Tread == 1) Paddle = Select(paddle, .82, 1.25);
        Wear = wear;
    }

    // Both local and remote workshop builds apply this once after Setup and Equip.
    public void TuneField(int vehicle, int acceleration, int speed)
    {
        double launch = .8 + .1 * Clamp(acceleration, 0, 7);
        double stretch = .8 + .1 * Clamp(speed, 0, 7);
        Pull *= launch;
        ThrottleRate *= launch;
        Watts *= launch * Sqrt(stretch);
        Gearing /= stretch;
        if (vehicle != 6 || _kind != 5) return;

        const double weight = 1.12, lift = .038;
        Mass *= weight;
        Inertia *= (float)weight;
        Damping *= Sqrt(weight);
        Stiffness *= weight;
        Gearing *= weight;
        AirDrag *= 1.1;
        Com += lift;
        // The Expedition body sits higher. Keep the contact patch and cage
        // consistent with the new center of mass, including after a recovery.
        foreach (var wheel in _wheels) wheel.anchor -= Vector3.Up * (float)lift;
        Cage(BodyRadius, BodyReach, Com);
    }

    public double RedlineMph() => 10250 / RpmPerRad * _wheels[^1].radius / (_ratios[6] * Gearing) * 2.2369363;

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
