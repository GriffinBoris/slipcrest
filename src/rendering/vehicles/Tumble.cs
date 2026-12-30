using Godot;
using Slipcrest.Simulation.Terrain;
using Slipcrest.Simulation.Vehicles;
using static System.Math;
using static Slipcrest.Rendering.Vehicles.RiderStance;

namespace Slipcrest.Rendering.Vehicles;

/// <summary>Articulated body relative to its release point. Only Advance integrates time.</summary>
public partial class Tumble : RefCounted
{
    private const int Core = 0, Spine = 1, Head = 2, Left = 3, Right = 10, Count = 17;
    private static readonly int[] Sides = [Left, Right];
    private static readonly int[] Torso = [Core, Spine, Left, Right, Left + 3, Right + 3];
    // Shoulder, elbow, palm, hip, knee, ankle and toe on each side.
    private static readonly float[] Radius = [.14f, .163f, .176f,
        .096f, .073f, .067f, .095f, .101f, .083f, .069f, .096f, .073f, .067f, .095f, .101f, .083f, .069f];
    private static readonly double[] InverseMass = [.34, .27, .54,
        .67, .92, 1.26, .51, .73, .84, 1.12, .67, .92, 1.26, .51, .73, .84, 1.12];

    public Vector3[] Points { get; } = new Vector3[Count];
    public Vector4[] Links { get; } = new Vector4[28];
    public Vector3 Origin { get; private set; }
    public double Heading { get; private set; }
    public double Flank { get; private set; }
    public double Age { get; private set; }
    public int Contacts { get; private set; }
    public Vector3 DustAt { get; private set; }
    public Vector3 DustVelocity { get; private set; }
    private readonly Vector3[] _velocity = new Vector3[Count], _before = new Vector3[Count];
    private readonly float[] _surface = new float[Count];
    private SandSimulation _sand = null!;
    private Basis _angle;
    private double _trace;

    public void Launch(RiderStance rig, VehicleDynamics body, SandSimulation sand)
    {
        _sand = sand;
        Age = _trace = 0;
        Contacts = 0;
        DustVelocity = Vector3.Zero;
        Origin = body.Position;
        var travel = body.CrashVelocity;
        Heading = new Vector2(travel.X, travel.Z).Length() > 1 ? Atan2(travel.X, travel.Z) : body.CrashYaw;
        var jacket = rig.Jacket.GlobalTransform;
        _angle = jacket.Basis;
        Points[Core] = jacket.Origin - Origin;
        Points[Spine] = Points[Core] + _angle.Y * .439f;
        Points[Head] = rig.Head.GlobalPosition - Origin;
        for (int k = 0; k < 2; k++)
        {
            int i = Sides[k];
            ref readonly var side = ref rig.Sides[k];
            Points[i] = side.Sleeve.GlobalPosition - Origin;
            Points[i + 1] = side.Forearm.GlobalPosition - Origin;
            Points[i + 2] = side.Palm.GlobalPosition - Origin;
            Points[i + 3] = side.Thigh.GlobalPosition - Origin;
            Points[i + 4] = side.Boot.GlobalPosition - Origin;
            Points[i + 5] = side.Sole.GlobalPosition - Origin;
            Points[i + 6] = Points[i + 5] + side.Sole.GlobalBasis.Z * .157f;
        }
        int count = 0;
        void Bone(int a, int b)
        {
            float length = Points[a].DistanceTo(Points[b]);
            Links[count++] = new(a, b, length, length);
        }
        // Preserve the shoulder and pelvis widths and diagonals.
        foreach (int a in Torso)
            foreach (int b in Torso)
                if (a < b) Bone(a, b);
        Bone(Spine, Head);
        foreach (int i in Sides)
        {
            Bone(i, Head);
            Bone(i, i + 1);
            Bone(i + 1, i + 2);
            Bone(i + 3, i + 4);
            Bone(i + 4, i + 5);
            Bone(i + 5, i + 6);
        }
        var axle = new Basis(Vector3.Up, (float)Heading).X;
        var rotation = body.CrashSpin.LimitLength(5) + axle * (float)Clamp(travel.Length() * .14, 1.2, 4);
        var eject = Vector3.Up * (float)(1.4 + Min(.85, travel.Length() * .061));
        Flank = body.Orientation.Y.Dot(axle) < -.04 ? -1 : 1;
        eject += axle * (float)(Flank * 3.15);
        double lift = 0;
        for (int i = 0; i < Count; i++)
        {
            var at = Origin + Points[i];
            lift = Max(lift, sand.Height(at.X, at.Z, Origin.Y) + Radius[i] - at.Y);
            _velocity[i] = travel * .91f + eject + rotation.Cross(Points[i] - Points[Core]);
        }
        // Correct a late impact once for the intact skeleton.
        Origin += Vector3.Up * (float)lift;
    }

    private void Limit(int a, int b, double lo, double hi)
    {
        var axis = Points[b] - Points[a];
        double sq = axis.LengthSquared();
        if (sq < .0000001 || (sq >= lo * lo && sq <= hi * hi)) return;
        double d = Sqrt(sq);
        var fix = axis * (float)((d - Clamp(d, lo, hi)) / (d * (InverseMass[a] + InverseMass[b])));
        Points[a] += fix * (float)InverseMass[a];
        Points[b] -= fix * (float)InverseMass[b];
    }

    private Basis Axes()
    {
        var y = Points[Core].DirectionTo(Points[Spine]);
        var z = (Points[Left] - Points[Right]).Cross(y).Normalized();
        return z.LengthSquared() > .5 ? new Basis(y.Cross(z), y, z) : _angle;
    }

    private void Constrain()
    {
        var front = Axes().Z;
        Limit(Core, Head, .615, .68);
        Limit(Left + 4, Right + 4, .205, 1.03);
        Limit(Left + 5, Right + 5, .178, 1.38);
        foreach (int i in Sides)
        {
            Limit(i, i + 2, .192, .568);
            Limit(i + 3, i + 5, .29, .788);
            Limit(i + 4, i + 6, .36, .486);
            Limit(Head, i + 1, .255, .67);
            Limit(Head, i + 2, .245, 1);
            Limit(Spine, i + 2, .232, 1);
            Limit(Spine, i + 4, .255, 1);
            Limit(Core, i + 5, .34, .89);
            // Keep the knee and elbow on their bending side.
            int knee = i + 4;
            var shin = Points[knee + 1] - Points[knee - 1];
            var pole = front.Slide(shin.Normalized()).Normalized();
            float bend = (Points[knee] - Points[knee - 1]).Dot(pole);
            if (bend < .012f) Points[knee] += pole * (.012f - bend) * .43f;
            var flex = Points[i + 2] - Points[i];
            var back = -front.Slide(flex.Normalized()).Normalized();
            float angle = (Points[i + 1] - Points[i]).Dot(back);
            if (angle < -.006f) Points[i + 1] += back * (-.006f - angle) * .24f;
        }
        foreach (var link in Links) Limit((int)link.X, (int)link.Y, link.Z, link.W);
        for (int i = 0; i < Count; i++) Points[i].Y = Max(Points[i].Y, _surface[i]);
    }

    public void Advance(double dt) => Advance(dt, true);

    internal void Advance(double dt, bool mark)
    {
        if (dt <= 0) return;
        Age += dt;
        // Somebody in the sea just floats and goes where the water goes.
        var center = Center();
        var wash = _sand.Water(center.X, center.Z, _sand.Height(center.X, center.Z, center.Y));
        var stream = new Vector3(wash.Flow.X, 0, wash.Flow.Y);
        for (int i = 0; i < Count; i++)
        {
            _before[i] = Points[i];
            double wet = wash.Depth > 0 ? Clamp((wash.Surface - Origin.Y - Points[i].Y) * 5, 0, 1) : 0;
            _velocity[i] += Vector3.Up * (float)(VehicleDynamics.Gravity * (1.05 * wet - 1) * dt);
            _velocity[i] = _velocity[i].Lerp(stream, (float)(wet * (1 - Exp(-dt * 3))));
            _velocity[i] *= (float)Exp(-dt * (.085 + .018 * _velocity[i].Length()));
            Points[i] += _velocity[i] * (float)dt;
            var at = Origin + Points[i];
            _surface[i] = (float)(_sand.Height(at.X, at.Z, at.Y + .5) - Origin.Y + Radius[i]);
        }
        for (int iteration = 0; iteration < 6; iteration++) Constrain();
        _angle = Axes();
        _trace += dt;
        DustVelocity = Vector3.Zero;
        for (int i = 0; i < Count; i++)
        {
            var v = ((Points[i] - _before[i]) / (float)dt).LimitLength(52);
            if (Points[i].Y < _surface[i] + .001)
            {
                Contacts++;
                var at = Origin + Points[i];
                var n = _sand.Normal(at.X, at.Z, y: at.Y + .5);
                if (_velocity[i].LengthSquared() > Max(1, DustVelocity.LengthSquared()))
                {
                    DustVelocity = _velocity[i];
                    DustAt = at - Vector3.Up * Radius[i];
                }
                double incoming = Max(0, -_velocity[i].Dot(n));
                var tangent = v.Slide(n);
                double slide = tangent.Length();
                double friction = Min(slide, dt * 5.3 + incoming * .31 + dt * slide * 1.15);
                v = tangent.MoveToward(Vector3.Zero, (float)friction) + n * (float)Min(1.32, incoming * .14);
                if (v.LengthSquared() < .0225) v = Vector3.Zero;
                if (mark && _trace > .024 && i <= Head && slide > 1)
                {
                    _sand.Imprint(at, Origin + _before[i], .28, .37, slide * .21, dt,
                        0, .34, 0, Vector2.Up, 0, 0, .5, 0, 0, 0, 0, 0);
                    _trace = 0;
                }
            }
            _velocity[i] = v;
        }
    }

    public Vector3 Center() => Origin + (Points[Core] + Points[Spine]) * .5f;

    public void Pose(RiderStance rig)
    {
        rig.Pilot.TopLevel = true;
        rig.Pilot.GlobalTransform = new(Basis.Identity, Origin);
        rig.Jacket.Transform = new(_angle, Points[Core]);
        var y = Points[Spine].DirectionTo(Points[Head]);
        var z = _angle.X.Cross(y).Normalized();
        rig.Head.Transform = new(new Basis(y.Cross(z), y, z), Points[Head]);
        for (int k = 0; k < 2; k++)
        {
            int i = Sides[k];
            ref readonly var side = ref rig.Sides[k];
            Segment(side.Sleeve, Points[i], Points[i + 1], .31f, _angle.Z);
            Segment(side.Forearm, Points[i + 1], Points[i + 2], .263f, _angle.Z);
            side.Palm.Transform = new(side.Forearm.Basis.Orthonormalized(), Points[i + 2]);
            Segment(side.Thigh, Points[i + 3], Points[i + 4], .402f, _angle.Z);
            Segment(side.Boot, Points[i + 4], Points[i + 5], .392f, _angle.Z);
            var f = Points[i + 5].DirectionTo(Points[i + 6]);
            var left = (Points[i + 4] - Points[i + 5]).Cross(f).Normalized();
            side.Sole.Transform = new(new Basis(left, f.Cross(left), f), Points[i + 5]);
        }
    }
}
