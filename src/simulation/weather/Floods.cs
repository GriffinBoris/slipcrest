using System.IO;
using System.Runtime.InteropServices;
using Godot;

namespace Slipcrest.Simulation.Weather;

/// <summary>Where the water of a plateau goes over its rim: the edge, the way out and the square
/// metres of rock behind it.</summary>
[StructLayout(LayoutKind.Sequential)]
internal readonly record struct Rim(Vector3 Lip, Vector2 Out, float Area);

/// <summary>What tools/floods.py has found in the finished survey.</summary>
internal static class Floods
{
    internal static readonly byte[] Survey = Godot.FileAccess.GetFileAsBytes("res://assets/island/floods.bin");
    // The file begins with the fingerprint of the height map that it was made from.
    internal const int Fingerprint = 32;
    internal static readonly Rim[] Rims = Load();

    private static Rim[] Load()
    {
        if (Survey.Length < Fingerprint + 4) throw new InvalidDataException("Missing flood survey. Run python3 tools/floods.py");
        var rest = Survey.AsSpan(Fingerprint);
        return MemoryMarshal.Cast<byte, Rim>(rest.Slice(4, MemoryMarshal.Read<int>(rest) * Marshal.SizeOf<Rim>())).ToArray();
    }
}
