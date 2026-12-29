#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class LifeShapes
{
    // Broad outline of a weathered pillar, as fractions of its height and
    // radius: a wide foot, a waist, a hard shoulder and an overhanging cap.
    private static readonly Vector2[] Pillar =
    [
        new(-1, 1.22f), new(0, 1.2f), new(.12f, 1.06f), new(.26f, .95f), new(.42f, .81f), new(.52f, .77f), new(.56f, .88f), new(.62f, .87f),
        new(.70f, .76f), new(.84f, .69f), new(.9f, .8f), new(.97f, .8f), new(1, .72f)
    ];

    private readonly FastNoiseLite _weather = new() { Seed = 4417, Frequency = 1, FractalOctaves = 3 };

    private static float Outline(float y)
    {
        for (int i = 1; i < Pillar.Length; i++)
            if (y <= Pillar[i].X)
                return Mathf.Lerp(Pillar[i - 1].Y, Pillar[i].Y, (y - Pillar[i - 1].X) / (Pillar[i].X - Pillar[i - 1].X));
        return Pillar[^1].Y;
    }

    /// <summary>Emit one band of a closed ring. Bands with different smoothing
    /// groups keep a crisp edge between a rock face and the ledge above it.</summary>
    private void Band(Vector3[] low, Vector3[] high, float shade0, float shade1, uint group)
    {
        batch.SetSmoothGroup(group);
        for (int j = 0; j < low.Length; j++)
        {
            int k = (j + 1) % low.Length;
            foreach (var (v, shade) in new[] { (low[j], shade0), (low[k], shade0), (high[k], shade1), (low[j], shade0), (high[k], shade1), (high[j], shade1) })
            {
                batch.SetColor(new Color(shade, shade, shade));
                batch.AddVertex(v);
            }
        }
    }

    /// <summary>A pillar of sandstone beds. Hard beds stand out as ledges and
    /// soft ones weather back. Vertical joints split every bed into its own
    /// blocks, some of which have slipped or fallen away.</summary>
    public void column(Vector3 at, double radius, double height, double tilt)
    {
        const int Sides = 30;
        float r = (float)radius, h = (float)height, lean = (float)tilt * .19f;
        float spin = random.Randf() * Mathf.Tau, phase = random.Randf() * Mathf.Tau;
        float y = -1.6f * r;
        uint group = 1;
        Vector3[] last = null;
        float previous = .8f;
        bool seam = false;
        while (y < h)
        {
            // Massive beds, parted by thin seams that weather back.
            bool hard = !seam;
            seam = hard && random.Randf() < .62f;
            float thick = r * (hard ? random.RandfRange(.2f, .52f) : random.RandfRange(.035f, .09f));
            if (y < 0) thick = -y;
            float top = h - y - thick < .06f * r ? h : y + thick;
            float set = (hard ? random.RandfRange(-.018f, .035f) : -random.RandfRange(.045f, .1f)) * r;
            int blocks = random.RandiRange(6, 10);
            float turn = random.Randf() * Mathf.Tau;
            var slip = new float[blocks];
            for (int i = 0; i < blocks; i++) slip[i] = hard ? random.RandfRange(-.03f, .03f) * r - (random.Randf() < .12f ? .1f * r : 0) : 0;
            var foot = new Vector3[Sides];
            var brow = new Vector3[Sides];
            for (int j = 0; j < Sides; j++)
            {
                float angle = Mathf.Tau * j / Sides;
                var ray = new Vector3(Mathf.Cos(angle), 0, Mathf.Sin(angle));
                float plan = 1 + .10f * Mathf.Sin(angle * 3 + phase) + .07f * Mathf.Sin(angle * 5 + spin) + .035f * Mathf.Sin(angle * 8 + spin);
                float u = Mathf.PosMod(angle + turn + .18f * Mathf.Sin(angle * 2), Mathf.Tau) / Mathf.Tau * blocks;
                int block = Math.Min((int)u, blocks - 1);
                float joint = 1 - Mathf.SmoothStep(0, .19f, Math.Min(u - block, 1 - (u - block)));
                for (int end = 0; end < 2; end++)
                {
                    float level = end == 0 ? y : top;
                    float reach = r * plan * Outline(level / (level < 0 ? 1.6f * r : h)) + set + slip[block];
                    reach -= joint * (hard ? .055f : .03f) * r;
                    // Rain rounds the upper lip and undercuts the foot.
                    reach -= (end == 0 ? .034f : .026f) * r;
                    var q = at + ray * reach;
                    reach += .075f * r * _weather.GetNoise3D(q.X * .31f, level * .31f, q.Z * .31f);
                    q = at + ray * reach;
                    q.X += lean * level;
                    q.Y += level + r * (.045f * Mathf.Sin(angle * 4 + phase) + .085f * ray.X);
                    if (end == 0) foot[j] = q;
                    else brow[j] = q;
                }
            }
            float tone = (hard ? .94f : .79f) + random.RandfRange(-.05f, .05f);
            if (last != null) Band(last, foot, previous * .86f, tone * .7f, group++);
            Band(foot, brow, tone * .84f, tone, group++);
            last = brow;
            previous = tone;
            y = top;
        }
        // A low, broken dome closes the cap.
        for (int ring = 1; ring < 4; ring++)
        {
            float f = ring / 3f;
            var next = new Vector3[Sides];
            var centre = Vector3.Zero;
            foreach (var v in last) centre += v / Sides;
            for (int j = 0; j < Sides; j++)
            {
                next[j] = last[j].Lerp(centre, ring == 3 ? 1 : .36f);
                next[j].Y += r * (.05f * (1 - f) + .05f * _weather.GetNoise2D(next[j].X * .4f, next[j].Z * .4f));
            }
            Band(last, next, previous, previous, group);
            last = next;
        }
    }

    public void _arch()
    {
        foreach (double side in new[] { -1.0, 1.0 })
        {
            column(new Vector3((float)(side * 14), 0, 0), 6.8, 19.3, -side * .74);
            column(new Vector3((float)(side * 18), 0, 1), 6.2, 12.2, -side * .6);
            column(new Vector3((float)(side * 22), 0, -1), 4.6, 7.5, side * .56);
        }
        // The span. Its beds are level even though the arch curves through
        // them, so ledges run straight across the crown.
        const int Rows = 58, Sides = 34;
        Vector3[] last = null;
        for (int i = 0; i <= Rows; i++)
        {
            float a = Mathf.Pi * i / Rows, cos = Mathf.Cos(a), sin = Mathf.Sin(a);
            var crown = new Vector3(cos * 12, sin * 12 + 5, Mathf.Sin(a * 4) * .6f);
            var ring = new Vector3[Sides];
            for (int j = 0; j < Sides; j++)
            {
                float b = Mathf.Tau * j / Sides;
                // Between a circle and a slab: flatter faces with worn corners.
                float square = Mathf.Pow(Mathf.Pow(Math.Abs(Mathf.Cos(b)), 3.4f) + Mathf.Pow(Math.Abs(Mathf.Sin(b)), 3.4f), -1 / 3.4f);
                float r = (3.02f + 1.38f * Math.Abs(cos)) * Mathf.Lerp(1, square, .55f);
                var ray = new Vector3(cos * Mathf.Cos(b), sin * Mathf.Cos(b), Mathf.Sin(b) * 1.2f);
                var q = crown + ray * r;
                float level = q.Y + .7f * _weather.GetNoise2D(q.X * .06f, q.Z * .06f);
                float bed = Mathf.Abs(Mathf.PosMod(level / 1.7f, 1) - .5f) * 2;
                r += .34f * (Mathf.SmoothStep(.25f, .55f, bed) - .5f);
                r += .62f * _weather.GetNoise3D(q.X * .13f, q.Y * .13f, q.Z * .13f) + .25f * _weather.GetNoise3D(q.X * .43f, q.Y * .43f, q.Z * .43f);
                ring[j] = crown + ray * r;
            }
            if (last != null) Band(last, ring, .92f, .92f, 0);
            last = ring;
        }
    }

    /// <summary>Fallen blocks. Each starts as a sphere cut by random planes, which
    /// leaves flat fracture faces between edges the wind has rounded.</summary>
    private void Boulders()
    {
        (Vector3 At, float Size, int Rows)[] blocks =
        [
            (new(0, .42f, 0), 1.22f, 11), (new(1.62f, .16f, .42f), .72f, 8), (new(-1.12f, .06f, 1.05f), .46f, 6), (new(.62f, .02f, -1.42f), .36f, 5), (new(2.1f, 0, -.52f), .25f, 5)
        ];
        foreach (var (at, size, rows) in blocks)
        {
            var cuts = new Vector3[11];
            var depth = new float[cuts.Length];
            for (int i = 0; i < cuts.Length; i++)
            {
                cuts[i] = new Vector3(random.Randfn(), random.Randfn() * .8f, random.Randfn()).Normalized();
                depth[i] = random.RandfRange(.60f, .92f);
            }
            var stretch = new Vector3(random.RandfRange(.9f, 1.32f), random.RandfRange(.62f, .88f), random.RandfRange(.8f, 1.1f));
            var turn = new Basis(Vector3.Up, random.Randf() * Mathf.Tau) * new Basis(Vector3.Right, random.RandfRange(-.32f, .32f));
            int sides = rows * 2;
            Vector3[] last = null;
            for (int i = 0; i <= rows; i++)
            {
                float a = Mathf.Pi * i / rows;
                var ring = new Vector3[sides];
                for (int j = 0; j < sides; j++)
                {
                    float b = Mathf.Tau * j / sides;
                    var ray = new Vector3(Mathf.Sin(a) * Mathf.Cos(b), -Mathf.Cos(a), Mathf.Sin(a) * Mathf.Sin(b));
                    float reach = 1.05f;
                    for (int k = 0; k < cuts.Length; k++)
                    {
                        float facing = ray.Dot(cuts[k]);
                        if (facing > .05f) reach = Math.Min(reach, depth[k] / facing);
                    }
                    reach *= 1 + .06f * _weather.GetNoise3D(ray.X * 2.1f + at.X, ray.Y * 2.1f, ray.Z * 2.1f);
                    ring[j] = at + turn * (ray * stretch * (reach * size));
                }
                if (last != null) Band(last, ring, i == 1 ? .7f : .93f, .93f, 0);
                last = ring;
            }
        }
    }
}
