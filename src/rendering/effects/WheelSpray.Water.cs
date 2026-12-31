using Godot;
using Slipcrest.Simulation.Vehicles;
using static Slipcrest.Simulation.MathEx;

namespace Slipcrest.Rendering.Effects;

public partial class WheelSpray
{
    private static ArrayMesh? _patches, _fewPatches;

    // The patches of torn water of one strip, and then as many single drops.
    // splash.gdshader gives each its place and turns it to the eye.
    private static ArrayMesh PatchMesh(bool lean)
    {
        ref var mesh = ref lean ? ref _fewPatches : ref _patches;
        if (mesh != null) return mesh;
        int patches = lean ? 4 : 12, count = 2 * patches;
        var points = new Vector3[4 * count];
        var turns = new Vector2[4 * count];
        var chances = new Vector2[4 * count];
        var indices = new int[6 * count];
        for (int i = 0; i < count; i++)
        {
            for (int k = 0; k < 4; k++)
            {
                points[4 * i + k] = new(k is 0 or 3 ? -1 : 1, k < 2 ? -1 : 1, 0);
                turns[4 * i + k] = new((i % patches + .5f) / patches, 0);
                chances[4 * i + k] = new((i + .5f) / 24, i / patches);
            }
            new[] { 0, 1, 2, 0, 2, 3 }.Select(k => 4 * i + k).ToArray().CopyTo(indices, 6 * i);
        }
        using var arrays = new Godot.Collections.Array();
        arrays.Resize((int)Mesh.ArrayType.Max);
        arrays[(int)Mesh.ArrayType.Vertex] = points;
        arrays[(int)Mesh.ArrayType.TexUV] = turns;
        arrays[(int)Mesh.ArrayType.TexUV2] = chances;
        arrays[(int)Mesh.ArrayType.Index] = indices;
        mesh = new ArrayMesh();
        mesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
        return mesh;
    }

    // Water that a tire or the frame pushes out of its way opens like a fan to each side. It
    // is a plume that points sideways: what leaves low shoots out flat over the water.
    private void Part(int i, double dt)
    {
        ref readonly var stir = ref _stirs[i];
        ref readonly var splash = ref _splash[i];
        float speed = (float)stir.Speed, girth = (float)stir.Girth;
        var on = new Vector3(stir.Motion.X, 0, stir.Motion.Z) / Mathf.Max(speed, .01f);
        var left = Vector3.Up.Cross(on);
        // It leaves where the tire cuts into the surface, a little ahead of the hub.
        var at = stir.At + on * Mathf.Min(.3f, .8f * (float)stir.Draft);
        // A puddle goes up muddy, but its fans carry no pieces of the ground.
        Color colour = default;
        float clear = .45f + .55f * (float)Smooth(.02, .3, stir.Depth);
        var soil = splash.Fan < Least ? default : Spoil.At(at, 1, out colour).In(clear, ref colour) with { Water = 1 };
        for (int hand = -1; hand <= 1; hand += 2)
        {
            float lean = 1 + .8f * hand * splash.Lean;
            var kick = on * (.2f * speed) + left * (hand * splash.Out * lean * .85f) + Vector3.Up * (splash.Up * .74f * (.5f + .5f * lean));
            var aim = new Moment(at + left * (hand * .45f * girth), kick, 0, 4 + .9 * speed, clear * splash.Fan * lean * Mathf.Min(3.2f, 1.2f + .11f * speed),
                .45f * splash.Out, Heading(on), .1f, soil, colour, 1, Mathf.Pi / 2);
            if (Stream(4 + 2 * i + (hand + 1) / 2, aim, aim.At - on * (float)(speed * dt), dt) && _count[0] + _count[1] == 0) Point(new(-on.X, -on.Z), at, dt);
        }
    }
}
