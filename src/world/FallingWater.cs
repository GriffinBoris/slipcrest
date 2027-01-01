using Godot;
using Slipcrest.Rendering.Effects;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.World;

/// <summary>What one sees of a cataract: sheets that fall in front of each other, scraps
/// that they lose, spray and foam at the foot, and mist that goes with the wind. All of it
/// follows the clock of the ride.</summary>
internal partial class FallingWater : Node3D
{
    // Numbers in the shaders run on whole parts of this many seconds.
    private const double Round = 1024;
    private const int Sheets = 3, Across = 18, Down = 44;
    // Clouds of mist on their way from each spot, and single drops with each body of spray.
    private const int Puffs = 5, Drops = 7;
    private readonly List<ShaderMaterial> _paints = [];

    public override void _Ready()
    {
        foreach (var edge in Cataract.Edges)
        {
            var out_ = new Vector3(edge.Out.X, 0, edge.Out.Y);
            var foot = new Vector3(edge.Lip.X, (float)edge.Foot, edge.Lip.Z) + out_ * (float)(edge.Pace * edge.Falls);
            float body = (float)Math.Min(1, edge.Flow);
            var pose = new Basis(new(-out_.Z, 0, out_.X), Vector3.Up, out_);
            var room = new Aabb(new Vector3(-16, (float)edge.Foot - edge.Lip.Y - 2, -16), new(32, (float)(edge.Lip.Y - edge.Foot) + 12, 40));
            Hang(new MeshInstance3D { Mesh = Curtain(edge) }, Paint("cataract", 2, edge, body), Transform3D.Identity);
            Hang(Crowd(StormGrains.Quads(1 + Drops), body > .5f ? 240 : 90, room), Paint("cataract_spray", 3, edge, body), new(pose, edge.Lip));
            var pool = new Transform3D(pose, foot + new Vector3(0, .05f, 0));
            if (Island.Standing(foot.X, foot.Z) > Island.Height(foot.X, foot.Z))
                Hang(new MeshInstance3D { Mesh = Pool(pool) }, Paint("cataract_foam", 1, edge, body), pool);
            Mist(edge, foot, out_, body);
        }
    }

    private void Hang(GeometryInstance3D node, Material paint, Transform3D pose)
    {
        node.MaterialOverride = paint;
        node.Transform = pose;
        node.CastShadow = GeometryInstance3D.ShadowCastingSetting.Off;
        node.VisibilityRangeEnd = 1800;
        AddChild(node);
    }

    private ShaderMaterial Paint(string shader, int order, Edge edge, float body)
    {
        var paint = new ShaderMaterial { Shader = GD.Load<Shader>($"res://shaders/{shader}.gdshader"), RenderPriority = order };
        paint.SetShaderParameter("falls", (float)edge.Falls);
        paint.SetShaderParameter("pace", (float)edge.Pace);
        paint.SetShaderParameter("half_wide", (float)edge.Half);
        paint.SetShaderParameter("body", body);
        _paints.Add(paint);
        return paint;
    }

    // The way of the water as a mesh: down its course, over the edge and through the air. The
    // sheets part from each other after the edge, because some of the water is faster.
    private static ArrayMesh Curtain(Edge edge)
    {
        var course = new List<(Vector3 At, Vector2 Ahead, double Time, double Wide)>();
        double long_ = 0;
        for (int i = 1; i < edge.Course.Length; i++) long_ += edge.Course[i].DistanceTo(edge.Course[i - 1]);
        double gone = 0;
        for (int i = 1; i < edge.Course.Length; i++)
        {
            Vector3 a = edge.Course[i - 1], b = edge.Course[i], before = i > 1 ? edge.Course[i - 2] : a * 2 - b, after = i + 1 < edge.Course.Length ? edge.Course[i + 1] : b + new Vector3(edge.Out.X, 0, edge.Out.Y) * a.DistanceTo(b);
            int steps = Mathf.CeilToInt(a.DistanceTo(b));
            for (int k = 0; k < steps; k++)
            {
                float t = (float)k / steps;
                Vector3 at = a.CubicInterpolate(b, before, after, t), on = a.CubicInterpolate(b, before, after, t + .01f);
                double left = long_ - gone - t * a.DistanceTo(b);
                course.Add((at, new Vector2(on.X - at.X, on.Z - at.Z).Normalized(), -left / edge.Pace, 1.12));
            }
            gone += a.DistanceTo(b);
        }
        double fall = edge.Lip.Y - edge.Foot;
        for (int k = 0; k <= Down; k++)
        {
            double down = fall * Math.Pow((double)k / Down, 1.5), t = Math.Sqrt(2 * down / 9.81);
            course.Add((edge.Lip + new Vector3(edge.Out.X * (float)(edge.Pace * t), (float)-down, edge.Out.Y * (float)(edge.Pace * t)), edge.Out, t, 1 + .008 * down));
        }
        var points = new List<Vector3>();
        var normals = new List<Vector3>();
        var tangents = new List<float>();
        var places = new List<Vector2>();
        var kinds = new List<Vector2>();
        var corners = new List<int>();
        // From the wall outward, so that the nearer one covers the farther one.
        for (int sheet = 0; sheet < Sheets; sheet++)
        {
            double part = 3.0 * sheet / (Sheets - 1) - 1.5;
            int first = points.Count;
            foreach (var (at, ahead, time, wide) in course)
            {
                double fast = time > 0 ? 1 + .07 * part : 1, half = edge.Half * wide * (time > 0 ? 1 - .05 * Math.Abs(part) : 1);
                var middle = time > 0 ? new Vector3(edge.Lip.X + (at.X - edge.Lip.X) * (float)fast, at.Y, edge.Lip.Z + (at.Z - edge.Lip.Z) * (float)fast) : at;
                var side = new Vector3(-ahead.Y, 0, ahead.X);
                var on = new Vector3(ahead.X * (float)edge.Pace, (float)(-9.81 * Math.Max(0, time)), ahead.Y * (float)edge.Pace).Normalized();
                for (int i = 0; i <= Across; i++)
                {
                    float aside = 2f * i / Across - 1;
                    points.Add(middle + side * (float)(aside * half));
                    normals.Add(side.Cross(on).Normalized());
                    tangents.AddRange([side.X, side.Y, side.Z, 1]);
                    places.Add(new((float)(aside * half), (float)time));
                    kinds.Add(new(sheet, Math.Abs(aside)));
                }
            }
            for (int k = 0; k + 1 < course.Count; k++)
            {
                // Before the edge it is a single sheet.
                if (sheet > 0 && course[k].Time < 0) continue;
                for (int i = 0; i < Across; i++)
                {
                    int a = first + k * (Across + 1) + i, b = a + Across + 1;
                    corners.AddRange([a, b, a + 1, a + 1, b, b + 1]);
                }
            }
        }
        var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points.ToArray();
        arrays[(int)Mesh.ArrayType.Normal] = normals.ToArray();
        arrays[(int)Mesh.ArrayType.Tangent] = tangents.ToArray();
        arrays[(int)Mesh.ArrayType.TexUV] = places.ToArray();
        arrays[(int)Mesh.ArrayType.TexUV2] = kinds.ToArray();
        arrays[(int)Mesh.ArrayType.Index] = corners.ToArray();
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return mesh;
    }

    // A flat piece of the pool around the foot, with its place in metres and how deep the water is there.
    private static ArrayMesh Pool(Transform3D pose)
    {
        const int across = 37, along = 27;
        var points = new Vector3[across * along];
        var places = new Vector2[points.Length];
        var depths = new Vector2[points.Length];
        var corners = new List<int>();
        for (int i = 0; i < points.Length; i++)
        {
            int x = i % across, z = i / across;
            points[i] = new(x - across / 2, 0, z - 8);
            places[i] = new(points[i].X, points[i].Z);
            var at = pose * points[i];
            depths[i] = new((float)(Island.Standing(at.X, at.Z) - Island.Height(at.X, at.Z)), 0);
            if (x > 0 && z > 0) corners.AddRange([i - across - 1, i - across, i, i - across - 1, i, i - 1]);
        }
        var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points;
        arrays[(int)Mesh.ArrayType.Normal] = Array.ConvertAll(points, _ => Vector3.Up);
        arrays[(int)Mesh.ArrayType.TexUV] = places;
        arrays[(int)Mesh.ArrayType.TexUV2] = depths;
        arrays[(int)Mesh.ArrayType.Index] = corners.ToArray();
        var mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return mesh;
    }

    private static MultiMeshInstance3D Crowd(Mesh piece, int count, Aabb room, bool kinds = false)
    {
        var mesh = new MultiMesh { TransformFormat = MultiMesh.TransformFormatEnum.Transform3D, UseCustomData = kinds, Mesh = piece, InstanceCount = count };
        for (int i = 0; i < count; i++) mesh.SetInstanceTransform(i, Transform3D.Identity);
        // The shader moves them, so they need a box of their own to be seen by.
        return new() { Multimesh = mesh, CustomAabb = room };
    }

    // The same clouds as over hot water, only that these rise from the spray.
    private void Mist(Edge edge, Vector3 foot, Vector3 out_, float body)
    {
        int spots = body > .5f ? 14 : 3;
        var random = new Random(11);
        var mist = Crowd(StormGrains.Quads(1), spots * Puffs, new(foot - new Vector3(60, 5, 60), new(120, 70, 120)), true);
        var side = new Vector3(-out_.Z, 0, out_.X);
        for (int i = 0; i < spots * Puffs; i++)
        {
            if (i % Puffs == 0) random = new(11 + i);
            var at = foot + side * (float)((random.NextSingle() * 2 - 1) * (edge.Half + 2 * body)) + out_ * (random.NextSingle() * 7 - 2) * body;
            mist.Multimesh.SetInstanceTransform(i, new(Basis.Identity, at));
            mist.Multimesh.SetInstanceCustomData(i, new(.2f + body * random.NextSingle(), .6f + 2.6f * body, 0));
        }
        var paint = Paint("steam", 3, edge, body);
        paint.SetShaderParameter("billow", GD.Load<Texture2D>("res://assets/sky/billow.png"));
        Hang(mist, paint, Transform3D.Identity);
    }

    /// <summary>What every rider sees at this moment of the shared clock.</summary>
    internal void Animate(double clock)
    {
        foreach (var paint in _paints) paint.SetShaderParameter("clock", (float)(clock % Round));
    }
}
