using Godot;
using Slipcrest.Simulation.Vehicles;
using static System.Math;

namespace Slipcrest.Gameplay;

public partial class ChallengeSession
{
    // Snapshot eligible bodies once. Keep no scene references across roster changes.
    private readonly record struct Rider(int Id, Vector3 Position, float Speed, bool Grounded, bool Disabled);
    private readonly Rider[] _riders = new Rider[Capacity];
    private int _count;
    public Godot.Collections.Dictionary Sick { get; } = new();
    public double Grace { get; set; }
    public int Carrier { get; set; }

    public void BeginSample() => _count = 0;
    public void Sample(int id, VehicleDynamics m)
    {
        if (_count < Capacity)
            _riders[_count++] = new(id, m.Position, m.Velocity.Length(), m.Grounded, m.Disabled > 0);
    }

    private bool Contested(int me, Vector2 goal)
    {
        for (int i = 0; i < _count; i++)
        {
            ref readonly var r = ref _riders[i];
            if (r.Id != me && r.Grounded && new Vector2(r.Position.X, r.Position.Z).DistanceTo(goal) <= 13) return true;
        }
        return false;
    }

    private bool Escorting(int me, int owner)
    {
        for (int i = 0; i < _count; i++)
        {
            ref readonly var lead = ref _riders[i];
            if (lead.Id != owner || lead.Speed <= 4.5) continue;
            for (int j = 0; j < _count; j++)
            {
                ref readonly var escort = ref _riders[j];
                if (escort.Id == owner || (me != owner && escort.Id != me)) continue;
                if (escort.Speed > 3 && escort.Position.DistanceTo(lead.Position) < 36.58) return true;
            }
        }
        return false;
    }

    private bool Infected(int id) => _mode == Mode.Infection ? Sick.ContainsKey(id) : Carrier == id;

    public void Contacts(int owner, double dt)
    {
        if (Roster.Count == 0) return;
        if (!Roster.ContainsKey(Carrier))
        {
            if (Roster.ContainsKey(owner)) Carrier = owner;
            else
            {
                Carrier = int.MaxValue;
                foreach (var row in Roster) Carrier = Min(Carrier, row.Key.AsInt32());
            }
            Sick[Carrier] = true;
            Grace = 2;
        }
        Grace = Max(0, Grace - dt);
        if (Grace > 0) return;
        for (int i = 0; i < _count; i++)
        {
            ref readonly var source = ref _riders[i];
            if (!Infected(source.Id) || source.Disabled) continue;
            for (int j = 0; j < _count; j++)
            {
                ref readonly var other = ref _riders[j];
                if (i == j || other.Disabled || (_mode == Mode.Infection && Infected(other.Id))) continue;
                if (source.Position.DistanceSquaredTo(other.Position) >= 12.25) continue;
                if (_mode == Mode.Tag)
                {
                    Carrier = other.Id;
                    Grace = 2;
                }
                else
                {
                    Sick[other.Id] = true;
                    Grace = .55;
                }
                return;
            }
        }
    }

    public void ScoreRing(int me, Vector2 center, double radius, double dt)
    {
        for (int i = 0; i < _count; i++)
        {
            ref readonly var r = ref _riders[i];
            if (r.Disabled || r.Id == Carrier || !Roster.TryGetValue(r.Id, out var prior)) continue;
            if (new Vector2(r.Position.X, r.Position.Z).DistanceTo(center) <= radius)
                Roster[r.Id] = Min(60, prior.AsDouble() + dt);
        }
        Score = Roster.TryGetValue(me, out var score) ? score.AsDouble() : 0;
    }
}
