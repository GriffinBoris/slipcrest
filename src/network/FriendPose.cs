#nullable disable
using Godot;
using Slipcrest.Network;

namespace Slipcrest.Runtime;

public partial class FriendPose : RefCounted
{
    // The low nibble identifies the model. A schema change also invalidates
    // historical terrain sweeps using a different ground or contact solver.
    public const int PREVIOUS_MAGIC = 0x53435050;
    public const int MAGIC = 0x53435060;
    public const double LIMIT = 2.0 * Sand.PERIOD;
    public const double ALTITUDE_LIMIT = 768.0;
    public const int WHEEL_WORDS = 18;
    public const int RUT_WORD = 30;

    public static int byte_count(Machine m)
    {
        return PoseCodec.Bytes(m.physics);
    }

    public static bool valid_basis(Basis basis)
    {
        return basis.IsFinite() && basis.IsEqualApprox(basis.Orthonormalized()) && Math.Abs(basis.Determinant() - 1.0) <= .001;
    }

    public static byte[] encode(Machine m)
    {
        Basis basis = m.basis;
        if (!valid_basis(basis))
        {
            return Array.Empty<byte>();
        }
        return PoseCodec.Encode(m.physics, (uint)(MAGIC | m.kind), basis.GetRotationQuaternion());
    }

    public static bool apply(Machine m, byte[] data, double blend) => apply(m, data, blend, false);
    public static bool apply(Machine m, byte[] data, double blend, bool check_only)
    {
        return PoseCodec.Apply(m.physics, m.sand.soil, (uint)(MAGIC | m.kind), data, blend, check_only);
    }
}
