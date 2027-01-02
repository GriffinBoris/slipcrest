using Godot;

namespace Slipcrest.Audio;

/// <summary>Sound between walls and a roof. What goes in comes back from all sides, a
/// little duller each time, until it has died away.</summary>
internal sealed class Hall
{
    // Ways to a wall and back, in samples. They share no divisor, or the room would ring.
    private static readonly int[] Ways = [1103, 1327, 1583, 1871, 2203, 2557, 2969, 3461];
    // It is sixty decibels down after this many seconds.
    private const float Dies = 1.7f, Dulls = .34f, Deep = .016f;
    private static readonly float[] Kept = Array.ConvertAll(Ways, way => MathF.Pow(10, -3f * way / (AudioBank.Rate * Dies)));
    private readonly float[][] _lines = Array.ConvertAll(Ways, way => new float[way]);
    private readonly int[] _at = new int[Ways.Length];
    private readonly float[] _dull = new float[Ways.Length];
    private Vector2 _bass;

    internal void Clear()
    {
        foreach (var line in _lines) Array.Clear(line);
        Array.Clear(_dull);
        _bass = default;
    }

    internal Vector2 Pass(Vector2 sound)
    {
        // The lowest notes would pile up into a drone.
        _bass += (sound - _bass) * Deep;
        sound -= _bass;
        Span<float> back = stackalloc float[Ways.Length];
        float sum = 0;
        for (int i = 0; i < Ways.Length; i++)
        {
            ref float dull = ref _dull[i];
            // Far below what anyone hears, tiny numbers only cost time.
            dull += (_lines[i][_at[i]] - dull) * Dulls + 1e-18f;
            back[i] = dull * Kept[i];
            sum += back[i];
        }
        sum *= 2f / Ways.Length;
        Vector2 heard = default;
        for (int i = 0; i < Ways.Length; i++)
        {
            // Every wall sends on to all others.
            _lines[i][_at[i]] = (i % 2 == 0 ? sound.X : sound.Y) + back[i] - sum;
            if (++_at[i] == Ways[i]) _at[i] = 0;
            float side = (i & 2) == 0 ? back[i] : -back[i];
            if (i % 2 == 0) heard.X += side; else heard.Y += side;
        }
        return heard;
    }
}
