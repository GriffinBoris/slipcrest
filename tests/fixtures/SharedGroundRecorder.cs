#nullable disable
using GArray = Godot.Collections.Array;
using System.Buffers.Binary;

namespace Slipcrest.Runtime;

public partial class SharedGroundRecorder : FriendLink
{
    public GArray sent_batches = new GArray();

    public override void send(int kind, byte[] payload)
    {
        if (kind == FriendLink.SOIL)
        {
            sent_batches.Add(BinaryPrimitives.ReadUInt32LittleEndian(payload.AsSpan(0)));
        }
    }
}
