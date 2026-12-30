using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;

namespace Slipcrest.Gameplay;

/// <summary>Ordered crossings shared by solo, split and room races at Heron Wash.</summary>
public partial class HeronRun : RefCounted
{
    public const int Ford = 1, Bank = 2, Count = 4;
    public static readonly Vector2 Start = new(Wash.X - 29, Wash.Z - 102);
    public static readonly Vector2 Finish = new(Wash.X - 42, Wash.Z + 121);
    private static readonly Vector2[] Water =
        [new(Wash.X - 6, Wash.Z - 34), new(Wash.X - 5, Wash.Z - 2), new(Wash.X - 5, Wash.Z + 23), Finish];
    private static readonly Vector2[] Rim =
        [new(Wash.X - 57, Wash.Z - 34), new(Wash.X - 65, Wash.Z - 2), new(Wash.X - 65, Wash.Z + 23), Finish];

    // Each gate spans a constant-Z plane. The first crossing commits only
    // that rider to the chosen line. Both paths rejoin at the same checker.
    public static bool Available(Vector2 center, double extent) =>
        center.IsFinite() && center.X - extent < Wash.X - 84 && center.X + extent > Wash.X + 14 &&
        center.Y - extent < Start.Y && center.Y + extent > Finish.Y;

    public static float GridLane(int seat) =>
        ((seat + 1) / 2) * (seat % 2 == 1 ? -4.5f : 4.5f);

    public static Vector2 Gate(int step, int line) => (line == Bank ? Rim : Water)[step];
    public static float Width(int step) => step == Count - 1 ? 16 : 13;
    public static Vector2[] MainLine() => (Vector2[])Water.Clone();
    public int Line { get; private set; }
    public int Next { get; private set; }
    public double Split { get; private set; }
    public double SplitDelta { get; internal set; }
    public bool HasDelta { get; internal set; }
    public bool LineBest { get; internal set; }
    public string Label => Line switch { Ford => "FORD", Bank => "BANK", _ => "CHOOSE A LINE" };
    public Vector2 Target => Gate(Min(Next, Count - 1), Line);
    public Vector2 Alternate => Rim[0];
    public bool Missed => Next < Count && _last.Y > Target.Y + 1;
    public bool FinalGate => Next == Count - 1;
    public string Stage => FinalGate ? "FINISH" : $"{Next + 1} / {Count}";
    internal string Key(string route) => route + (Line == Ford ? "-ford" : "-bank");

    private Vector2 _last = Start;

    public void Reset(Vector2 from)
    {
        _last = from;
        Next = Line = 0;
        LastPass = Split = SplitDelta = 0;
        HasDelta = LineBest = false;
    }

    // A fall or teleport cannot create a crossing. Locate the crossing
    // inside the fixed step so both lines share a sub-tick finish clock.
    public bool Cross(Vector2 at, bool valid, double clock, double dt)
    {
        var from = _last;
        _last = at;
        if (!valid || Next == Count || at.Y <= from.Y || at.DistanceSquaredTo(from) > 16) return false;
        float z = Water[Next].Y;
        if (from.Y > z || at.Y <= z) return false;
        double u = (z - from.Y) / (at.Y - from.Y);
        double x = from.X + (at.X - from.X) * u;
        if (Next == 0)
        {
            if (Abs(x - Water[0].X) <= Width(0)) Line = Ford;
            else if (Abs(x - Rim[0].X) <= Width(0)) Line = Bank;
            else return false;
        }
        else if (Abs(x - Target.X) > Width(Next)) return false;
        ++Next;
        LastPass = Max(.001, clock - (1 - u) * dt);
        if (Next == Count - 1) Split = LastPass;
        return true;
    }

    public double LastPass { get; private set; }

    // Resume behind the next gate on a firm approach. Never advance a
    // rider across a pending gate by resetting out of a trench.
    public Vector2 Recover(bool restart, float lane)
    {
        if (restart || Next < 2)
        {
            Reset(Start + new Vector2(lane, 0));
        }
        else
        {
            _last = (Line, Next) switch
            {
                (Ford, 2) => new(Wash.X - 6, Wash.Z - 1),
                (Bank, 2) => new(Wash.X - 65, Wash.Z - 1),
                (Ford, _) => new(Wash.X - 6, Wash.Z + 69),
                _ => new(Wash.X - 56, Wash.Z + 50)
            };
            _last.X += lane;
        }
        return _last;
    }
}
