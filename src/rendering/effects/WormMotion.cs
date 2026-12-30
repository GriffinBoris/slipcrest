using Godot;
using Slipcrest.Simulation.Terrain;
using static Slipcrest.Gameplay.Sandworm;
using static Slipcrest.Simulation.MathEx;
using static System.Math;

namespace Slipcrest.Rendering.Effects;

// Local play, multiplayer and replay draw the same trajectory. The head,
// plates and ejected clods are visual only and never touch vehicle state.
public partial class WormMotion : RefCounted
{
    public static void Draw(double t, Vector3 a, Vector3 b, double size, SandSimulation sand,
        MeshInstance3D head, MultiMesh claws, MultiMesh plates, SprayBatch mist, MultiMesh chunks)
    {
        double u = t / Bite;
        var p = Path(a, b, size, u);
        var forward = Tangent(a, b, size, u).Normalized();
        var right = Vector3.Up.Cross(forward).Normalized();
        var basis = new Basis(right, forward.Cross(right), forward);
        head.Transform = new(basis.Scaled(Vector3.One * (float)size), p);
        head.Visible = t > -.28 && t < Bite + .41;
        claws.VisibleInstanceCount = head.Visible ? 6 : 0;
        if (head.Visible)
        {
            double spread = Smooth(-.14, .62, t) * (1 - Smooth(1.46, 1.85, t));
            for (int j = 0; j < 6; ++j)
            {
                var frame = basis.Rotated(forward, (float)(Tau * j / 6 + .045 * Sin(4 * t)));
                var arm = frame.Rotated(frame.Y, (float)(-.64 + spread * 1.14));
                claws.SetInstanceTransform(j, new(arm.Scaled(Vector3.One * (float)size),
                    p + (float)size * (frame.X * 4.46f - forward * .69f)));
            }
        }
        int n = 0;
        int total = plates.InstanceCount;
        for (int j = 0; j < total; ++j)
        {
            // Midpoint integration keeps bands evenly spaced at the bend.
            double spacing = 2.48 * size;
            double middle = u - .5 * spacing / Tangent(a, b, size, u).Length();
            u -= spacing / Tangent(a, b, size, middle).Length();
            if (u < -.16) break;
            if (u > 1.18) continue;
            var d = Tangent(a, b, size, u).Normalized();
            var ring = new Basis(right, d.Cross(right), d).Rotated(d, (float)(.13 * Sin(u * 7 + t) + j * .067));
            float taper = (float)(1 - .91 * Smooth(14, 26, j));
            ring *= Basis.FromScale(new Vector3(taper, taper, 1) * (float)size);
            plates.SetInstanceTransform(n++, new(ring, Path(a, b, size, u)));
        }
        plates.VisibleInstanceCount = n;
        mist.Clear();
        Spoil.At(a, 0, out var colour);
        if (t < .68)
        {
            for (int i = 0; i < 12; ++i)
            {
                double when = t - i * .074;
                if (when >= 0 || when < Track) continue;
                var ridge = a + (a - b).Normalized() * (float)(-when * 9) + right * (float)(Sin(when * 3.2) * 1.6);
                ridge.Y = (float)sand.Height(ridge.X, ridge.Z);
                Cloud(mist, colour, ridge, t - when + .055, .37, sand.AirAt(a), 4);
            }
        }
        Cloud(mist, colour, a, t + .13, size, sand.AirAt(a), 44);
        Cloud(mist, colour, b, t - Bite + .11, size, sand.AirAt(b), 44);
        mist.Draw();
        n = 0;
        for (int k = 0; k < 2; ++k)
        {
            double time = t - k * Bite + .1;
            if (time < 0 || time > 2.7) continue;
            for (int i = 0; i < 70; ++i)
            {
                double v = i * .37373 % 1, life = time - v * .33;
                if (life < 0) continue;
                double h = life * (5 + 12 * v - 8.5 * life);
                if (h < 0) continue;
                var dir = new Vector3((float)Cos(i * 2.4), 0, (float)Sin(i * 2.4));
                var at = (k == 0 ? a : b) + dir * (float)(4 + life * (4 + i % 11)) + Vector3.Up * (float)h;
                float r = (float)(.075 + .105 * v);
                chunks.SetInstanceTransform(n++, new(new Basis(dir, (float)(life * 6)).Scaled(new(r, r * 2.6f, r)), at));
            }
        }
        chunks.VisibleInstanceCount = n;
    }

    private static void Cloud(SprayBatch frame, Color colour, Vector3 origin, double t, double intensity, Vector3 wind, int total)
    {
        if (t <= 0 || t > 3.2) return;
        for (int i = 0; i < total; ++i)
        {
            double u = i * .618034 % 1, v = i * .37373 % 1, a = i * 2.39996, life = t - v * .29;
            if (life <= 0 || life >= 1.85 + .97 * u) continue;
            var dir = new Vector3((float)Cos(a), 0, (float)Sin(a));
            var launch = origin + dir * (float)(2.8 + v * 1.9) * (float)intensity;
            double f = life / (1.85 + .97 * u);
            var p = launch + (dir * (float)(5 + v * 7) + Vector3.Up * (float)(2 + u * 8)) * (float)intensity * (float)(1 - Exp(-life * 1.49));
            p += wind * (float)life * .31f;
            float size = (float)((2.3 + 7.8 * Sqrt(f)) * intensity);
            if (frame.Full) return;
            SprayBatch.Puff(frame.Add(), p, size, size * (1 + .47 * v), colour, u, v, f, 1.1 * (1 - f) * Smooth(0, .13, life));
        }
    }
}
