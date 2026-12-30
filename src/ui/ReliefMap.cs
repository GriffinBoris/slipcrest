using Godot;
using Slipcrest.Gameplay;
using Slipcrest.Simulation.Terrain;
using static System.Math;

namespace Slipcrest.Runtime;

/// <summary>Hillshade from the ride's actual immutable survey. The window,
/// road polylines and elevation section change only when the map moves.</summary>
internal sealed class ReliefMap
{
    private const int Width = 690, Height = 540, Stride = Width + 2, Samples = 128;
    internal static readonly Rect2 Frame = new(590, 80, 920, 720);
    private static readonly ParallelOptions Workers = new() { MaxDegreeOfParallelism = 4 };
    private ImageTexture? _texture;
    private Vector2 _center;
    private float _span;
    private Vector2[][]? _routes;
    private int _request;
    private byte[]? _rgba;
    private float[]? _height;
    internal readonly List<(int Id, Vector2[] Path)> Lines = [];
    internal readonly Vector2[] Section = new Vector2[Samples + 1];
    internal float Climb { get; private set; }
    internal float Descent { get; private set; }
    internal float Grade { get; private set; }

    internal void Clear()
    {
        _request++;
        _span = 0;
        _routes = null;
        _height = null;
        _rgba = null;
        _texture = null;
        Lines.Clear();
    }

    internal void Profile(TerrainField field, SundialTrail road, bool reverse)
    {
        float lo = float.MaxValue, hi = float.MinValue;
        float step = road.Length / Samples;
        Climb = Descent = Grade = 0;
        for (int i = 0; i <= Samples; i++)
        {
            var p = road.At((reverse ? Samples - i : i) * step);
            float elevation = (float)field.Base(p.X, p.Y);
            if (i > 0)
            {
                float dh = elevation - Section[i - 1].Y;
                Climb += Max(0, dh);
                Descent += Max(0, -dh);
                Grade = Max(Grade, Abs(dh) / step);
            }
            lo = Min(lo, elevation);
            hi = Max(hi, elevation);
            Section[i] = new(92 + 428f * i / Samples, elevation);
        }
        for (int i = 0; i <= Samples; i++)
            Section[i].Y = 688 - 63 * (Section[i].Y - lo) / Max(hi - lo, 15);
    }

    private static byte Byte(float c) => (byte)Clamp(c, 0, 255);

    // Rapid panning can supersede a chart before its survey finishes. Only
    // publish the newest result, and keep all texture work on the main thread.
    internal async void Request(RideAtlas atlas, TerrainField field, Vector2 center, float span, Vector2[][]? routes)
    {
        int request = ++_request;
        if (_texture != null && _center == center && _span == span && _routes == routes)
        {
            atlas.chart = _texture;
            return;
        }
        atlas.chart = null;
        var height = _height ?? new float[Stride * (Height + 2)];
        var pixels = _rgba ?? new byte[Width * Height * 4];
        _height = null;
        _rgba = null;
        await Task.Run(() => Survey(field, center, span, height, pixels));
        if (request != _request || !GodotObject.IsInstanceValid(atlas)) return;
        _height = height;
        _rgba = pixels;
        atlas.chart = Publish(center, span, routes, pixels);
    }

    internal ImageTexture Draw(TerrainField field, Vector2 center, float span, Vector2[][]? routes = null)
    {
        if (_texture != null && _center == center && _span == span && _routes == routes) return _texture;
        _request++;
        var height = _height ??= new float[Stride * (Height + 2)];
        var pixels = _rgba ??= new byte[Width * Height * 4];
        Survey(field, center, span, height, pixels);
        return Publish(center, span, routes, pixels);
    }

    private static void Survey(TerrainField field, Vector2 center, float span, float[] height, byte[] pixels)
    {
        float cell = span / Width;
        float left = center.X - (Width - 1) * .5f * cell;
        float top = center.Y - (Height - 1) * .5f * cell;
        // Open any lazy survey files on the calling thread. Workers below
        // read immutable managed arrays, never mutable pages or textures.
        _ = field.Base(401, 420);
        _ = Coast.Bed;
        _ = Coast.Layers;
        bool flooded = field.Flooded;
        Parallel.For(0, Height + 2, Workers, y =>
        {
            float z = top + (y - 1) * cell;
            for (int x = 0, k = y * Stride; x < Stride; x++)
                height[k + x] = (float)field.Base(left + (x - 1) * cell, z);
        });
        float interval = span > 8000 ? 40 : span < 1150 ? 5 : 15;
        Parallel.For(0, Height, Workers, y =>
        {
            int k = (y + 1) * Stride + 1, j = y * Width * 4;
            float z = top + y * cell;
            for (int x = 0; x < Width; x++, k++, j += 4)
            {
                float h = height[k], u = left + x * cell;
                float dx = .5f * (height[k + 1] - height[k - 1]);
                float dz = .5f * (height[k + Stride] - height[k - Stride]);
                float slope = MathF.Sqrt(dx * dx + dz * dz);
                float light = (cell + .94f * dx + 1.33f * dz) / MathF.Sqrt(cell * cell + slope * slope);
                // Attenuate contours when the projected distance between
                // lines approaches one pixel on a steep or distant face.
                float width = Min(.31f * interval, slope * 1.12f);
                float dist = Abs(h - MathF.Round(h / interval) * interval);
                float line = Max(0, 1 - dist / Max(.00001f, width)) * Min(1, width / .17f);
                float shade = (.45f + .53f * Clamp(light, -.53f, 1.86f)) * (1 - .28f * line);
                float low = Clamp((h + 8) * (1f / 70), 0, 1);
                float high = Clamp((h - 52) * (1f / 110), 0, 1);
                float salt = (float)TerrainField.Playa(u, z);
                float r = 41 + 105 * low + 78 * high + 79 * salt;
                float g = 64 + 41 * low + 70 * high + 85 * salt;
                float b = 64 + 9 * low + 40 * high + 68 * salt;
                float rock = TerrainField.Sundial(u, z).X;
                r = Mathf.Lerp(r, 158 + 34 * high, rock);
                g = Mathf.Lerp(g, 88 + 34 * high, rock);
                b = Mathf.Lerp(b, 60 + 26 * high, rock);
                if (z < Coast.Start)
                {
                    var coast = Coast.Sample(u, z);
                    float leaf = Clamp(coast.X * 1.3f, 0, 1);
                    r = Mathf.Lerp(r, 43, leaf);
                    g = Mathf.Lerp(g, 86, leaf);
                    b = Mathf.Lerp(b, 57, leaf);
                    if (h < 0)
                    {
                        float shallows = 1 - Mathf.SmoothStep(0, 10, -h);
                        r = 22 + 26 * shallows;
                        g = 54 + 85 * shallows;
                        b = 77 + 60 * shallows;
                    }
                }
                if (flooded && h < Wash.Level && Wash.Contains(u, z))
                {
                    r = 21; g = 147; b = 169;
                }
                pixels[j] = Byte(r * shade);
                pixels[j + 1] = Byte(g * shade);
                pixels[j + 2] = Byte(b * shade);
                pixels[j + 3] = 255;
            }
        });
    }

    private ImageTexture Publish(Vector2 center, float span, Vector2[][]? routes, byte[] pixels)
    {
        _routes = routes;
        _span = span;
        _center = center;
        using var image = Image.CreateFromData(Width, Height, false, Image.Format.Rgba8, pixels);
        if (_texture == null) _texture = ImageTexture.CreateFromImage(image);
        else _texture.Update(image);
        ClipLines();
        return _texture;
    }

    // Slab intersection in chart space. Keep separate strokes when a
    // winding trail leaves the map and enters again on the same edge.
    private static bool Clip(Vector2 p, Vector2 d, ref float from, ref float to)
    {
        var frame = Frame.Grow(-5);
        for (int i = 0; i < 2; i++)
        {
            float near = frame.Position[i] - p[i], far = frame.End[i] - p[i];
            if (Abs(d[i]) < .00001f)
            {
                if (near > 0 || far < 0) return false;
                continue;
            }
            float a = near / d[i], b = far / d[i];
            from = Max(from, Min(a, b));
            to = Min(to, Max(a, b));
        }
        return from < to;
    }

    private void ClipLines()
    {
        Lines.Clear();
        var points = new List<Vector2>();
        Vector2 Project(Vector2 p) => Frame.GetCenter() + (p - _center) * (Frame.Size.X / _span);
        for (int id = 0; id < (_routes?.Length ?? SundialTrail.All.Length); id++)
        {
            var path = _routes?[id] ?? SundialTrail.All[id].Path;
            var start = Project(path[0]);
            for (int i = 1; i < path.Length; i++)
            {
                var end = Project(path[i]);
                float from = 0, to = 1;
                if (Clip(start, end - start, ref from, ref to))
                {
                    if (points.Count == 0) points.Add(start.Lerp(end, from));
                    var next = start.Lerp(end, to);
                    if (points[^1].DistanceSquaredTo(next) > 3 || to < 1 || i == path.Length - 1)
                        points.Add(next);
                }
                if (to < 1 || i == path.Length - 1 || !Frame.Grow(-5).HasPoint(end))
                {
                    if (points.Count > 1) Lines.Add((id, points.ToArray()));
                    points.Clear();
                }
                start = end;
            }
        }
    }
}
