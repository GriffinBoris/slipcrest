using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Rendering.Terrain;

/// <summary>Whether a camera can see anything of the sea. Behind the walls of a gorge the sea
/// costs as much as in the open, so it is left out there. Rays fan out over what the camera
/// has in view, each until it meets the sea or a slope that hides all of it. All of them have
/// to find such a slope in the same picture, close by. Where that takes too many steps, the
/// sea stays.</summary>
internal sealed class SeaSight
{
    private const int Ways = 256, Steps = 2400, Rest = 12;
    // So high a crest may stand above the calm sea, and so much lower a ridge may be between
    // two rays.
    private const float Crest = 6, Notch = 3;
    private static readonly Vector2[] Around = [.. Enumerable.Range(0, Ways).Select(i => Vector2.FromAngle(i * Mathf.Tau / Ways))];
    private int _way, _rest;

    internal bool Open(Camera3D camera)
    {
        var pose = camera.GlobalTransform;
        var size = camera.GetViewport().GetVisibleRect().Size;
        // The corner of the picture and a little more, as an angle around the eye. Whoever
        // looks steeply up or down has every direction in the picture.
        float corner = Mathf.Atan(Mathf.Tan(Mathf.DegToRad(camera.Fov) / 2) * Mathf.Sqrt(1 + size.X * size.X / Math.Max(1, size.Y * size.Y))) + .05f;
        var ahead = new Vector2(-pose.Basis.Z.X, -pose.Basis.Z.Z);
        float level = ahead.Length(), wide = Mathf.Sin(Math.Min(corner, Mathf.Pi / 2)) / Math.Max(.001f, level);
        return Open(pose.Origin, ahead / Math.Max(.001f, level), wide >= 1 ? -1 : Mathf.Sqrt(1 - wide * wide));
    }

    /// <summary>The same for all ways that lie within an angle of the one ahead, by its cosine.</summary>
    internal bool Open(Vector3 eye, Vector2 ahead, float least)
    {
        if (_rest > 0) { _rest--; return true; }
        // Out of a tunnel one sees what the hill above would hide.
        if (eye.Y < Island.Height(eye.X, eye.Z)) return true;
        int left = Steps;
        // The ray that met the sea last time comes first.
        for (int i = 0; i < Ways; i++, _way = (_way + 1) % Ways)
            if (Around[_way].Dot(ahead) >= least && Meets(eye, Around[_way], ref left)) return true;
        return false;
    }

    private bool Meets(Vector3 eye, Vector2 way, ref int left)
    {
        float steepest = float.NegativeInfinity;
        for (float away = 4; away < 2 * Island.Half; away += Mathf.Clamp(.06f * away, 4, 24))
        {
            if (--left < 0) { _rest = Rest; return true; }
            float high = (float)Island.Height(eye.X + way.X * away, eye.Z + way.Y * away), sea = (Crest - eye.Y) / away;
            if (high < 0 && sea >= steepest) return true;
            steepest = Math.Max(steepest, (high - Notch - eye.Y) / away);
            // Further out the sea only lies deeper than the slope in front of it.
            if (steepest > Math.Max(0, sea)) return false;
        }
        return false;
    }
}
