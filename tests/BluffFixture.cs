using Godot;
using Slipcrest.World;
using Slipcrest.Simulation.Terrain;
using System.Diagnostics;

namespace Slipcrest.Runtime;

public partial class BluffFixture : RefCounted
{
    public Vector4 Triangle(Vector3 center, Vector3 axis, float reach, float radius)
    {
        var query = new SurfaceProbe(center, axis.Normalized(), reach, radius, default, float.NaN);
        query.Face(new(-3, 0, -3), new(3, 0, -3), new(0, 0, 3));
        return query.Hit;
    }

    private sealed class Shelf
    {
        internal readonly Vector3[] Points;
        internal readonly int[] Index;
        internal readonly Aabb Box;
        internal readonly string Name;

        internal Shelf(MeshInstance3D model)
        {
            using var arrays = model.Mesh.SurfaceGetArrays(0);
            Points = arrays[(int)Mesh.ArrayType.Vertex].AsVector3Array();
            Index = arrays[(int)Mesh.ArrayType.Index].AsInt32Array();
            Name = model.Name;
            var pose = model.Transform;
            for (int i = 0; i < Points.Length; i++) Points[i] = pose * Points[i];
            Box = new Aabb(Points[0], Vector3.Zero);
            foreach (var p in Points) Box = Box.Expand(p);
        }

        internal void Brute(ref SurfaceProbe query)
        {
            if (!Box.Grow(query.Extent.Length()).HasPoint(query.Center)) return;
            for (int j = 0; j < Index.Length; j += 3)
                query.Face(Points[Index[j]], Points[Index[j + 1]], Points[Index[j + 2]]);
        }
    }

    // Aim a production chassis end-on at an exposed point. Look for a
    // locally planar section with no obstruction in the run-up. Include
    // impacts from underneath the overhangs that a height field misses.
    private static string Impact(Machine m, WorldContacts world, List<Shelf> shapes, bool roof)
    {
        float reach = (float)m.body_reach, radius = (float)m.body_radius;
        foreach (var scan in shapes)
        {
            var indices = scan.Index;
            var points = scan.Points;
            for (int f = 0; f < indices.Length; f += 3)
            {
                var a = points[indices[f]];
                var b = points[indices[f + 1]];
                var c = points[indices[f + 2]];
                var n = (c - a).Cross(b - a);
                if (n.LengthSquared() < .0064f) continue;
                n = n.Normalized();
                if (roof ? n.Y > -.46f || n.Y < -.95f : Mathf.Abs(n.Y) > .23f) continue;
                var face = (a + b + c) / 3;
                var start = face + n * (radius + reach - .062f);
                if (start.Y < Coast.Height(start.X, start.Z) + 3.5 || start.Y < 4) continue;
                var query = new SurfaceProbe(start, -n, reach, radius, default, float.NaN);
                BluffField.Contact(ref query);
                if (Mathf.Abs(query.Hit.W - .062f) > .0006f || query.Lever < reach - .002f) continue;
                if (BluffField.Clear(face, .5f)) return $"false clearance at {face}";
                m.spawn(new(start.X, start.Z));
                m.basis = Basis.LookingAt(n, Vector3.Up);
                m.p = start;
                m.spin = Vector3.Zero;
                m.v = -n * 6;
                world.Contact(m.physics, m.sand.soil);
                float shift = (m.p - start).Dot(n);
                if (shift < .059f || shift > .066f || m.v.Dot(n) < .32f || m.v.Length() > 1.3f ||
                    m.impact < .1 || !m.spin.IsFinite()) return $"impact failed at {face}, v {m.v} shift {shift}";
                var after = m.v;
                m.p += n * .26f;
                world.Contact(m.physics, m.sand.soil);
                if (m.v != after) return $"did not release at {face}";
                return "";
            }
        }
        return $"missing contact sample on {(roof ? "undercut" : "wall")}";
    }

    public string Compare(bool stress)
    {
        var watch = Stopwatch.StartNew();
        int expected = BluffField.Count;
        GD.Print($"Cliff contact setup {watch.Elapsed.TotalMilliseconds:0.00} ms for {expected} shelves");
        var data = BluffField.Landforms();
        try
        {
            if (expected != 8) return $"expected eight coastal patches, got {expected}";
            long micros = 0;
            int checks = 0, reference = 0, undercuts = 0, faces = 0;
            var shapes = new List<Shelf>();
            foreach (Node child in data.GetChildren())
            {
                if (child is not MeshInstance3D model) return $"missing mesh on {child.Name}";
                shapes.Add(new Shelf(model));
            }
            foreach (var model in shapes)
            {
                var points = model.Points;
                var indices = model.Index;
                int start = checks;
                faces += indices.Length / 3;
                for (int i = 0; i < indices.Length; i += 3 * (stress ? 3 : 47))
                {
                    var a = points[indices[i]];
                    var b = points[indices[i + 1]];
                    var c = points[indices[i + 2]];
                    var n = (c - a).Cross(b - a);
                    if (n.LengthSquared() < .00001f) continue;
                    n = n.Normalized();
                    var p = (a + b + c) / 3;
                    if (p.Y < Coast.Height(p.X, p.Z) + .16f) continue;
                    if (!BluffField.Near(p)) return $"outside bounds at {p} in {model.Name}";
                    if (n.Y < -.4f) ++undercuts;
                    var query = new SurfaceProbe(p + n * .125f, Vector3.Forward, 0, .25f, default, float.NaN);
                    long before = Stopwatch.GetTimestamp();
                    BluffField.Contact(ref query);
                    micros += Stopwatch.GetTimestamp() - before;
                    ++checks;
                    if (!(query.Hit.W >= .123f && query.Hit.W <= .25f) || !query.Hit.IsFinite())
                        return $"missed face {model.Name} {i / 3} at {p}, {query.Hit}";
                    if (i % 23 != 0) continue;
                    var middle = p + n * .94f;
                    var axis = (n + Vector3.Up * .74f + Vector3.Right).Normalized();
                    var fast = new SurfaceProbe(middle, axis, .81f, .67f, default, float.NaN);
                    var slow = fast;
                    BluffField.Contact(ref fast);
                    foreach (var shelf in shapes) shelf.Brute(ref slow);
                    if (Mathf.Abs(fast.Hit.W - slow.Hit.W) > .001f || fast.Hit.W > .671f)
                        return $"unequal response at {middle}: {fast.Hit.W} vs {slow.Hit.W}";
                    ++reference;
                }
                if (checks - start < 12) return $"buried patch {model.Name}";
            }
            using var sand = new Sand(412);
            using var contacts = new WorldContacts();
            for (int i = 0; i < 6; ++i)
            {
                using var m = Machine.Create(sand, i);
                foreach (bool roof in new[] { false, true })
                {
                    var failure = Impact(m, contacts, shapes, roof);
                    if (failure.Length != 0) return $"model {i}: {failure}";
                }
            }
            double average = micros * 1e6 / Stopwatch.Frequency / checks;
            GD.Print($"Bluff survey {faces} faces, {checks} contacts, {reference} brute-force references, {undercuts} undercuts, {average:0.00} us per query");
            if (checks < 320 || reference < 8 || undercuts < 3) return "insufficient active ledges";
            return "";
        }
        finally { data.Free(); }
    }
}
