using Godot;

namespace Slipcrest.Runtime;

internal sealed partial class DesertFauna
{
    private static readonly ShaderMaterial Pelt = new() { Shader = GD.Load<Shader>("res://shaders/hide.gdshader") };
    // Hip, knee and foot of each leg as tools/oryx.py sculpts them.
    internal static readonly Vector3 Withers = new(0, .104f, .43f);
    internal static readonly Vector3[] Hips = Legs(.132f, -.04f, .40f, -.40f), Feet = Legs(.147f, -.939f, .412f, -.412f);
    private static readonly Vector3[] Knees = [.. Hips.Select((hip, leg) => Knee(leg, hip, Feet[leg], Vector3.Back, 0))];
    private static readonly Transform3D[] UpperRest = [.. Hips.Select((hip, leg) => Segment(hip, Knees[leg], Vector3.Right).AffineInverse())],
        ShinRest = [.. Knees.Select((knee, leg) => Segment(knee, Feet[leg], Vector3.Right).AffineInverse())];

    // Two texels for the neck and three for each half of a leg.
    private const int Joints = 26;
    private static readonly ImageTexture Pose = new();
    private static readonly Image Rows = new();
    private static byte[] _joints = [];

    private static Vector3[] Legs(float x, float y, float front, float hind) =>
        [new(x, y, front), new(-x, y, front), new(x, y, hind), new(-x, y, hind)];

    /// <summary>Knees fold forward as the animal runs and hocks fold back.</summary>
    internal static Vector3 Knee(int leg, Vector3 hip, Vector3 foot, Vector3 ahead, float fold) =>
        leg < 2 ? hip.Lerp(foot, .58f) + ahead * (.020f + .11f * fold) : hip.Lerp(foot, .48f) - ahead * (.100f + .09f * fold);

    /// <summary>A bone from start to end. Y spans its length.</summary>
    internal static Transform3D Segment(Vector3 start, Vector3 end, Vector3 across)
    {
        Vector3 delta = end - start;
        Vector3 z = across.Cross(delta).Normalized();
        return new(new Basis(delta.Cross(z).Normalized(), delta, z), start);
    }

    private void Oryx()
    {
        var mesh = CampModels.Shape("oryx", "oryx");
        Pelt.SetShaderParameter("pose", Pose);
        mesh.SurfaceSetMaterial(0, Pelt);
        library["oryx"] = mesh;
    }

    /// <summary>Hand the joints of every animal to its skin. A row holds how far
    /// each bone has moved from the sculpted pose, in the frame of the body.</summary>
    internal static void Bend(List<Transform3D> bodies, List<Transform3D> necks, List<Transform3D> uppers, List<Transform3D> shins)
    {
        if (bodies.Count == 0) return;
        int rows = Pose.GetHeight();
        bool grow = rows < bodies.Count;
        if (grow) _joints = new byte[(rows = bodies.Count * 2) * Joints * 16];
        var texels = System.Runtime.InteropServices.MemoryMarshal.Cast<byte, Vector4>(_joints.AsSpan());
        for (int i = 0; i < bodies.Count; i++)
        {
            var row = texels.Slice(i * Joints, Joints);
            var frame = bodies[i].AffineInverse();
            var neck = frame * necks[i];
            var turn = neck.Basis.GetRotationQuaternion();
            row[0] = new(turn.X, turn.Y, turn.Z, turn.W);
            var shift = neck.Origin - Withers;
            // The head stays nearly upright over the grass as the neck comes down.
            row[1] = new(shift.X, shift.Y, shift.Z, -.70f * Math.Max(0, turn.X * Math.Sign(turn.W)));
            for (int leg = 0; leg < 4; leg++)
            {
                Write(row[(2 + 6 * leg)..], frame * uppers[4 * i + leg] * UpperRest[leg]);
                Write(row[(5 + 6 * leg)..], frame * shins[4 * i + leg] * ShinRest[leg]);
            }
        }
        Rows.SetData(Joints, rows, false, Image.Format.Rgbaf, _joints);
        if (grow) Pose.SetImage(Rows);
        else Pose.Update(Rows);
    }

    private static void Write(Span<Vector4> row, in Transform3D bone)
    {
        for (int i = 0; i < 3; i++)
            row[i] = new(bone.Basis.X[i], bone.Basis.Y[i], bone.Basis.Z[i], bone.Origin[i]);
    }
}
