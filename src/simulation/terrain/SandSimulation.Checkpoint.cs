using Godot;
using GArray = Godot.Collections.Array;
using GType = Godot.Variant.Type;

namespace Slipcrest.Simulation.Terrain;

public partial class SandSimulation
{
    // Stable Variant layout shared by local trails and private room checkpoints.
    // Capture the dense grain columns directly, without materializing a Parcel per row.
    internal byte[] Capture(GArray anchors, GArray keys)
    {
        using var flying = new GArray();
        for (int i = 0; i < _grains.Count; i++)
        {
            ref readonly var m = ref _grains.Movement[i];
            ref readonly var load = ref _grains.Loads[i];
            using var item = new GArray { m.Position, m.Velocity, load.Amount, load.Spread, m.Update, m.Age, load.Moisture, load.Bounced };
            if (load.Fineness >= 0) item.Add(load.Fineness);
            flying.Add(item);
        }
        using var fronts = new GArray();
        foreach (var fan in _slides)
        {
            using var row = new GArray { fan.position, fan.direction, fan.speed, fan.strength, fan.width,
                fan.age, fan.last, fan.duration, fan.transport, fan.undercut };
            fronts.Add(row);
        }
        using var wind = WindState();
        using var state = new GArray { unchecked((long)_random.State), ReleaseTime, fronts, wind, Lane, LocalLane, Grouped, Busy };
        if (Storm || FrontsEnabled || SkyOffset != 0 || WindSeed != 0)
        {
            using var weather = new GArray { Storm, FrontsEnabled, SkyOffset, WindSeed };
            state.Add(weather);
        }
        using var data = new GArray { Clock, anchors, keys, Snapshot(), flying, state };
        return GD.VarToBytes(data);
    }

    // Staging is deliberately separate from the live solver. Corruption in
    // the last compressed layer must leave the current ride untouched.
    internal sealed class Checkpoint
    {
        internal readonly List<Patch> Patches = new();
        internal readonly List<(Vector2I Key, byte[] Data, bool Legacy, float Relief)> Archived = new();
        internal readonly List<Slough> Fronts = new();
        internal readonly List<(Motion Motion, Load Load)> Grains = new();
        internal readonly List<Vector2I> Pending = new();
        internal GArray Marks = null!, Keys = null!;
        internal GArray? Wind;
        internal double Clock, Release;
        internal long Bytes;
        internal ulong Random;
        internal int Lane, LocalLane;
        internal bool Grouped, Busy, Storm, FrontsEnabled;
        internal double Offset;
        internal long Seed;

        private static bool Number(Variant v) => v.VariantType == GType.Float && double.IsFinite(v.AsDouble());
        private static bool Point(Variant v) => v.VariantType == GType.Vector2 && v.AsVector2().IsFinite();
        private static bool Vector(Variant v) => v.VariantType == GType.Vector3 && v.AsVector3().IsFinite();
        private static bool Range(Variant v, int upper) =>
            v.VariantType == GType.Int && v.AsInt64() >= 0 && v.AsInt64() < upper;

        internal bool Parse(byte[] header, int maxTiles, int maxResident)
        {
            var info = GD.BytesToVar(header);
            if (info.VariantType != GType.Array) return false;
            using var data = info.AsGodotArray();
            if (data.Count is not (5 or 6) || !Number(data[0])) return false;
            for (int i = 1; i < data.Count; i++)
                if (data[i].VariantType != GType.Array) return false;
            Clock = data[0].AsDouble();
            Marks = data[1].AsGodotArray();
            Keys = data[2].AsGodotArray();
            if (Marks.Count > 2 || Keys.Count > maxTiles) return false;
            foreach (var mark in Marks)
            {
                if (mark.VariantType != GType.Array) return false;
                using var row = mark.AsGodotArray();
                if (row.Count is not (2 or 3) || !Point(row[0]) || !Number(row[1]) || row.Count == 3 && !Number(row[2])) return false;
            }
            using var cells = data[3].AsGodotArray();
            foreach (var cell in cells)
            {
                if (cell.VariantType != GType.Vector2I) return false;
                Pending.Add(cell.AsVector2I());
            }
            using var flying = data[4].AsGodotArray();
            foreach (var parcel in flying)
            {
                if (parcel.VariantType != GType.Array) return false;
                using var row = parcel.AsGodotArray();
                if (row.Count is not (6 or 8 or 9) || !Vector(row[0]) || !Vector(row[1]) ||
                    !Number(row[2]) || !Point(row[3]) || !Number(row[4]) || !Number(row[5])) return false;
                var motion = new Motion
                {
                    Position = row[0].AsVector3(),
                    Velocity = row[1].AsVector3(),
                    Update = row[4].AsDouble(),
                    Age = row[5].AsDouble()
                };
                var load = new Load { Amount = row[2].AsDouble(), Spread = row[3].AsVector2(), Fineness = -1 };
                if (row.Count >= 8)
                {
                    if (!Number(row[6]) || row[6].AsDouble() is < 0 or > 1 || row[7].VariantType != GType.Bool) return false;
                    load.Moisture = row[6].AsDouble();
                    load.Bounced = row[7].AsBool();
                }
                if (row.Count == 9)
                {
                    if (!Number(row[8]) || row[8].AsDouble() is < 0 or > 1) return false;
                    load.Fineness = row[8].AsDouble();
                }
                Grains.Add((motion, load));
            }
            // Earlier trails had no active slope or wind schedule.
            if (data.Count == 5) return true;
            using var state = data[5].AsGodotArray();
            if (state.Count is not (6 or 8 or 9) || state[0].VariantType != GType.Int || !Number(state[1]) ||
                state[2].VariantType != GType.Array || state[3].VariantType != GType.Array ||
                !Range(state[4], maxResident + 1) || !Range(state[5], 50)) return false;
            Random = unchecked((ulong)state[0].AsInt64());
            Release = state[1].AsDouble();
            Lane = state[4].AsInt32();
            LocalLane = state[5].AsInt32();
            if (state.Count >= 8)
            {
                if (state[6].VariantType != GType.Bool || state[7].VariantType != GType.Bool) return false;
                Grouped = state[6].AsBool();
                Busy = state[7].AsBool();
            }
            if (state.Count == 9)
            {
                if (state[8].VariantType != GType.Array) return false;
                using var weather = state[8].AsGodotArray();
                if (weather.Count != 4 || weather[0].VariantType != GType.Bool || weather[1].VariantType != GType.Bool ||
                    !Number(weather[2]) || weather[3].VariantType != GType.Int) return false;
                Storm = weather[0].AsBool();
                FrontsEnabled = weather[1].AsBool();
                Offset = weather[2].AsDouble();
                Seed = weather[3].AsInt64();
            }
            using var fronts = state[2].AsGodotArray();
            if (fronts.Count > MaxFronts) return false;
            foreach (var item in fronts)
            {
                if (item.VariantType != GType.Array) return false;
                using var row = item.AsGodotArray();
                if (row.Count != 10 || !Point(row[0]) || !Point(row[1]) || row[9].VariantType != GType.Bool) return false;
                for (int i = 2; i < 9; i++) if (!Number(row[i])) return false;
                Fronts.Add(new Slough
                {
                    position = row[0].AsVector2(),
                    direction = row[1].AsVector2(),
                    speed = row[2].AsDouble(),
                    strength = row[3].AsDouble(),
                    width = row[4].AsDouble(),
                    age = row[5].AsDouble(),
                    last = row[6].AsDouble(),
                    duration = row[7].AsDouble(),
                    transport = row[8].AsDouble(),
                    undercut = row[9].AsBool()
                });
            }
            Wind = state[3].AsGodotArray();
            if (Wind.Count > maxResident) return false;
            foreach (var item in Wind)
            {
                if (item.VariantType != GType.Array) return false;
                using var row = item.AsGodotArray();
                if (row.Count != 3 || row[0].VariantType != GType.Vector2I || !Number(row[1]) || !Range(row[2], Side)) return false;
            }
            return true;
        }
    }

    internal void Install(Checkpoint saved)
    {
        Reset(_owner);
        Clock = saved.Clock;
        SampleAir(saved.Storm, saved.FrontsEnabled, saved.Offset, saved.Seed);
        foreach (var (key, block, legacy, relief) in saved.Archived)
        {
            Archive(key, block, relief);
            if (legacy) _legacy.Add(key);
        }
        foreach (var patch in saved.Patches) Register(patch);
        _slides.Clear();
        foreach (var front in saved.Fronts) _slides.Add(front);
        _grains.clear();
        Tossed = 0;
        foreach (var (motion, load) in saved.Grains)
        {
            _grains.Add(motion, load);
            Tossed += load.Amount;
        }
        foreach (var cell in saved.Pending) Wake(cell);
        if (saved.Wind == null) return;
        _random.State = saved.Random;
        ReleaseTime = saved.Release;
        RestoreWind(saved.Wind, saved.Lane, saved.LocalLane);
        // The queue already contained all saved cells. Coalesce only new work.
        Grouped = saved.Grouped;
        Busy = saved.Busy;
    }
}
