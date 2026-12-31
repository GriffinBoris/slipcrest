#nullable disable
using Godot;

namespace Slipcrest.Runtime;

internal struct SandPulse
{
    public double birth;
    public Vector3 origin;
    public Vector3 forward;
    public Vector3 across;
    public Vector3 gust;
    public double energy;
    public double turn;
    public double damp;
    public Color colour;
}
