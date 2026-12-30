using Godot;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Terrain;
using static System.Math;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Rendering.Terrain;

/// <summary>One course mesh for both views. Sewn edges share the posts' local frame.</summary>
public partial class HeronFlags : MeshInstance3D
{
    private readonly ShaderMaterial _cloth = new();
    private static readonly StringName Flow = "advection";
    private Vector4 _wind;
    public Vector4 Wind => _wind;
    public int Posts { get; private set; }

    public void WindAt(Vector4 flow, bool fullMotion)
    {
        var wind = new Vector4(flow.X, flow.Y, flow.Z, fullMotion ? 1 : .28f);
        if (_wind == wind) return;
        _wind = wind;
        _cloth.SetShaderParameter(Flow, wind);
    }

    public void Build(SandSimulation sand)
    {
        Name = "HeronFlags";
        _cloth.Shader = GD.Load<Shader>("res://shaders/heron_flags.gdshader");
        var origin = HeronRun.Start;
        Position = new(origin.X, Wash.Level, origin.Y);
        var banner = new Builder();
        for (int gate = 0; gate < HeronRun.Count; ++gate)
        {
            bool finish = gate == HeronRun.Count - 1;
            for (int line = HeronRun.Ford; line <= (finish ? HeronRun.Ford : HeronRun.Bank); ++line)
            {
                Vector2 center = HeronRun.Gate(gate, line);
                for (int side = -1; side <= 1; side += 2)
                {
                    double x = center.X + side * HeronRun.Width(gate);
                    double y = Max(Wash.Level, sand.Height(x, center.Y));
                    var foot = new Vector3((float)x, (float)y, center.Y) - Position;
                    banner.Post(foot, side, finish ? 1 : line == HeronRun.Ford ? 0 : .5f);
                    ++Posts;
                }
            }
        }
        Mesh = banner.Bake();
        MaterialOverride = _cloth;
        ExtraCullMargin = 1;
        WindAt(sand.FlowAt(Position), true);
    }

    private sealed class Builder
    {
        private readonly List<Vector3> _points = new();
        private readonly List<Vector2> _uv = new();
        private readonly List<Color> _codes = new();
        private readonly List<int> _indices = new();
        private Vector3 _foot;
        private Color _code;

        private void Vertex(Vector3 p, Vector2 uv)
        {
            _points.Add(_foot + p);
            _uv.Add(uv);
            _codes.Add(_code);
        }

        private void Quad(int a, int b, int c, int d)
        {
            _indices.Add(a); _indices.Add(b); _indices.Add(c);
            _indices.Add(c); _indices.Add(b); _indices.Add(d);
        }

        private void Tube(float bottom, float top, float radius, float material)
        {
            _code.G = material;
            for (int i = 0; i <= 8; ++i)
            {
                var rim = Vector2.FromAngle((float)(Tau * i / 8)) * radius;
                int n = _points.Count;
                Vertex(new(rim.X, bottom, rim.Y), new(i / 8f, 0));
                Vertex(new(rim.X, top, rim.Y), new(i / 8f, 1));
                if (i > 0) Quad(n - 2, n - 1, n, n + 1);
            }
        }

        public void Post(Vector3 foot, int side, float line)
        {
            _foot = foot;
            _code = new(line, 0, side < 0 ? 0 : 1);
            bool finish = line == 1;
            float top = finish ? 7.2f : 5.9f;
            Tube(-1.25f, top + .08f, .052f, 0);
            Tube(-.06f, 1.35f, .108f, .25f);
            Tube(1.14f, 1.23f, .11f, .5f);
            Tube(top - .08f, top + .09f, .064f, .5f);
            _code.G = 1;
            const int across = 10, rows = 20;
            for (int j = 0; j <= rows; ++j)
                for (int i = 0; i <= across; ++i)
                {
                    int n = _points.Count;
                    float u = (float)i / across, v = (float)j / rows;
                    float width = (finish ? 1.9f : 1.33f) - .24f * Pow4(1 - v);
                    float x = side * (.046f + width * u);
                    float y = Mathf.Lerp(1.54f + .26f * u, top - .28f * u * u, v);
                    Vertex(new(x, y, 0), new(u, v));
                    if (i > 0 && j > 0) Quad(n - across - 2, n - across - 1, n - 1, n);
                }
        }

        private static float Pow4(float v) => v * v * v * v;

        public ArrayMesh Bake()
        {
            using var arrays = new GArray();
            arrays.Resize((int)Mesh.ArrayType.Max);
            arrays[(int)Mesh.ArrayType.Vertex] = _points.ToArray();
            arrays[(int)Mesh.ArrayType.TexUV] = _uv.ToArray();
            arrays[(int)Mesh.ArrayType.Color] = _codes.ToArray();
            arrays[(int)Mesh.ArrayType.Index] = _indices.ToArray();
            var mesh = new ArrayMesh();
            mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
            return mesh;
        }
    }
}
