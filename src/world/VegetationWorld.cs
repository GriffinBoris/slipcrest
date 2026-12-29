using Godot;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.World;

// Colonies belong to the survey. Each eye selects its own nearest plants
// from the same bounded, deterministic population, even when riders separate.
public partial class VegetationWorld : RefCounted
{
    private const int Cell = 24, MaxCells = 512;
    private static readonly Vector2 Wind = new(-.357f, .934f);
    private readonly record struct Plant(int Kind, Vector3 Position, Color Appearance);
    private readonly Dictionary<Vector2I, Plant[]> _colonies = new();
    private readonly Queue<Vector2I> _order = new();
    private readonly RandomNumberGenerator _rng = new();
    private readonly List<Plant> _plants = new(36);
    private readonly float[][] _buffers = [[], [], [], []];
    private static readonly Vector2I[] Visits =
        (from z in Enumerable.Range(-7, 15)
         from x in Enumerable.Range(-7, 15)
         let d = z * z + x * x
         where d <= 53
         orderby d
         select new Vector2I(x, z)).ToArray();

    internal readonly BankPlants Banks = new();
    public int Cells => _colonies.Count;
    public void Clear()
    {
        _colonies.Clear();
        Banks.Reset();
        _order.Clear();
    }

    private static bool Open(TerrainField field, Vector2 p)
    {
        if (p.Y < Coast.Blend)
        {
            var zone = Coast.Sample(p.X, p.Y);
            if (zone.Y < 49 || zone.X > .16 || zone.X < -.23) return false;
        }
        if (Abs(p.X - 12288) < 1024 && Abs(p.Y) < 1024 || Abs(p.X) < 6 && Abs(p.Y - 123) < 288
            || Abs(p.X + 484) < 14 && Abs(p.Y - 575) < 215 || Abs(p.X - 149) < 62 && Abs(p.Y + 123) < 142) return false;
        if (p.DistanceSquaredTo(new(-214, -238)) < 2240 || p.DistanceSquaredTo(new(338, 370)) < 2240) return false;
        return field.Track(p.X, p.Y) <= .33;
    }

    // Small, connected stands of grass and scrub on the capillary fringe.
    // Use the same density budget, tire flattening and distance fade as dry plants.
    private void Bank(TerrainField field, Vector2I key)
    {
        for (int i = 0; i < 12; i++)
        {
            var p = ((Vector2)key + new Vector2(_rng.Randf(), _rng.Randf())) * Cell;
            if (Abs(p.X-Wash.X) < 8 || Abs(field.Base(p.X,p.Y)-Wash.Level-.25) > .44) continue;
            int count = _rng.RandiRange(8, 18);
            var direction = Vector2.FromAngle(_rng.Randf() * Mathf.Tau);
            for (int j = 0; j < count; j++)
            {
                var q = p + direction * _rng.Randfn(0, 2.1f) + direction.Orthogonal() * _rng.Randfn(0, .82f);
                double y = field.Base(q.X,q.Y) + field.Surface(q.X,q.Y).X;
                if (y < Wash.Level-.08 || y > Wash.Level+.93) continue;
                bool woody = y > Wash.Level+.22 && _rng.Randf() < .19;
                float size = _rng.RandfRange(.76f, 1.81f);
                var variation = new Color(_rng.Randf(), size, _rng.RandfRange(.83f, 1.25f), _rng.Randf());
                _plants.Add(new(woody ? 1 : 0, new(q.X,(float)y-.032f,q.Y), variation));
            }
        }
    }

    private Plant[] Colony(TerrainField field, long seed, Vector2I key)
    {
        if (_colonies.TryGetValue(key, out var cached)) return cached;
        if (_order.Count == MaxCells) _colonies.Remove(_order.Dequeue());
        _order.Enqueue(key);
        _plants.Clear();
        _rng.Seed = (ulong)(seed * 9840357L ^ key.X * 73856093L ^ key.Y * 19349663L ^ 195298L);
        if (field.Flooded && Abs(key.X*Cell+Cell/2-Wash.X)<106 && Abs(key.Y*Cell+Cell/2-Wash.Z)<86)
        {
            Bank(field,key);
            return _colonies[key] = _plants.ToArray();
        }
        for (int i = 0; i < 3; ++i)
        {
            var p = ((Vector2)key + new Vector2(_rng.Randf(), _rng.Randf())) * Cell;
            if (!Open(field, p)) continue;
            double h = field.Base(p.X, p.Y);
            var ahead = p + Wind * 12;
            var back = p - Wind * 12;
            double h1 = field.Base(ahead.X, ahead.Y), h2 = field.Base(back.X, back.Y);
            double high = field.Base(p.X + 9.0, p.Y) - field.Base(p.X - 9.0, p.Y);
            double grade = new Vector2((float)(high / 18), (float)((h1 - h2) / 24)).Length();
            double basin = Smooth(-1.3, 3.6, (h2 + h1) * .5 - h), lee = Smooth(-.1, 4, h2 - h);
            double spring = 1 - Smooth(7, 33, p.DistanceTo(new(26, 42)));
            double moisture = Clamp(.17 + .47 * basin + .3 * lee + .42 * field.Flow(p.X, p.Y).B + .37 * (1 - Smooth(15, 45, h)) + spring, 0, 1);
            double cover = moisture * (1 - Smooth(.16, .44, grade));
            if (_rng.Randf() > cover) continue;
            var tangent = new Vector2((float)(h2 - h1), (float)high).Normalized();
            var line = Wind.Lerp(Wind.Dot(tangent) > 0 ? tangent : -tangent, .48f).Normalized();
            int count = _rng.RandiRange(3, 7 + (int)(cover * 6));
            for (int j = 0; j < count; ++j)
            {
                bool woody = j == 0 || _rng.Randf() < .11;
                var offset = line * _rng.Randfn(1.1f, 3.8f) + line.Orthogonal() * _rng.Randfn(0, 1.69f);
                var q = p + offset;
                if (!Open(field, q)) continue;
                double bed = field.Base(q.X, q.Y);
                if (Abs(h - bed) > .43 * offset.Length() + .12) continue;
                bed += field.Surface(q.X, q.Y).X;
                double size = _rng.RandfRange(.48f, 1.32f) * (.6 + .6 * moisture) * (1 - .48 * Smooth(2, 9, offset.Length()));
                if (woody) size *= _rng.RandfRange(.63f, 1.05f);
                var data = new Color(_rng.Randf(), (float)size, (float)moisture, _rng.Randf());
                _plants.Add(new Plant(woody ? 1 : 0, new Vector3(q.X, (float)(bed - .03), q.Y), data));
            }
        }
        return _colonies[key] = _plants.ToArray();
    }

    public Godot.Collections.Array Inspect(TerrainField field, long seed, Vector2I key)
    {
        var rows = new Godot.Collections.Array();
        foreach (var p in Colony(field, seed, key))
            rows.Add(new Godot.Collections.Array { p.Kind, new Transform3D(Basis.Identity, p.Position), p.Appearance });
        return rows;
    }

    /// <summary>Close plants go to the fine mesh and its shadow twin. The rest,
    /// or any that overflow the close batch, go to the light mesh.</summary>
    public void Draw(TerrainField field, long seed, Vector2I center, bool reduced, MultiMesh[] near, MultiMesh[] shade, MultiMesh[] far)
    {
        Span<int> count = stackalloc int[4];
        for (int i = 0; i < 4; i++)
        {
            int size = (i < 2 ? near[i] : far[i - 2]).InstanceCount * 16;
            if (_buffers[i].Length != size) _buffers[i] = new float[size];
        }
        var middle = ((Vector2)center + Vector2.One * .5f) * Cell;
        foreach (var offset in Visits)
        {
            if (reduced && offset.LengthSquared() > 21) break;
            foreach (var plant in Colony(field, seed, center + offset))
            {
                var p = plant.Position;
                float away = new Vector2(p.X, p.Z).DistanceSquaredTo(middle);
                if (away > (plant.Kind == 0 ? 11664 : 23104)) continue;
                int k = plant.Kind;
                if (away > 1600 || count[k] * 16 >= _buffers[k].Length) k += 2;
                if (count[k] * 16 >= _buffers[k].Length) continue;
                // Row-major 3x4 identity transform plus RGBA custom data.
                var buffer = _buffers[k];
                int j = count[k]++ * 16;
                buffer[j] = buffer[j + 5] = buffer[j + 10] = 1;
                buffer[j + 3] = p.X;
                buffer[j + 7] = p.Y;
                buffer[j + 11] = p.Z;
                var color = plant.Appearance;
                buffer[j + 12] = color.R;
                buffer[j + 13] = color.G;
                buffer[j + 14] = color.B;
                buffer[j + 15] = color.A;
            }
        }
        for (int i = 0; i < 2; i++)
        {
            near[i].Buffer = shade[i].Buffer = _buffers[i];
            far[i].Buffer = _buffers[i + 2];
            near[i].VisibleInstanceCount = shade[i].VisibleInstanceCount = count[i];
            far[i].VisibleInstanceCount = count[i + 2];
        }
    }
}
