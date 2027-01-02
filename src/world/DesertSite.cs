#nullable disable
using Godot;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

public partial class DesertSite : RefCounted
{
    public Vector2I key;
    public int seed_id;
    public int style;
    public Vector2 center;
    public double yaw;
    public string title = "";
    /// <summary>What stands here. What grows has the name of its body, and everything else zero.</summary>
    internal readonly List<(string Kind, Transform3D Pose, uint Key)> Landmarks = [];
#if DEBUG
    public GArray landmarks
    {
        get
        {
            var result = new GArray();
            foreach (var (kind, pose, _) in Landmarks)
                result.Add(new GArray { kind, pose });
            return result;
        }
    }
#endif
    public Vector4[] rocks = Array.Empty<Vector4>();
    public int wildlife = 0;
    public bool balloon = false;
    public bool whirlwind = false;
}
