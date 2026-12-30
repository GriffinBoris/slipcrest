using Godot;
using System.Runtime.InteropServices;
using Slipcrest.Runtime;

namespace Slipcrest.World;

/// <summary>The fallen blocks of Whetstone Mesa. tools/slickrock.py places them
/// and also writes their tops into the slab, so a wheel climbs the same stone.</summary>
internal static class Boulders
{
    private static readonly string[] Shapes = ["boulder0", "boulder1", "boulder2", "boulder3", "blockA", "blockB", "blockC"];
    private const float Cell = 32, Reach = 700;
    // The terrain binds its height maps to it, so sand can bank against the feet.
    internal static readonly ShaderMaterial Stone = new() { Shader = GD.Load<Shader>("res://shaders/boulder.gdshader") };

    [StructLayout(LayoutKind.Sequential)]
    internal readonly record struct Pose(float Shape, float X, float Y, float Z, float Yaw, float Size);
    internal static readonly Pose[] All = MemoryMarshal.Cast<byte, Pose>(Godot.FileAccess.GetFileAsBytes("res://assets/sand/boulders.bin")).ToArray();

    internal static Mesh Shape(in Pose pose) => CampModels.Shape("landforms", Shapes[(int)pose.Shape]);
    internal static Transform3D Frame(in Pose pose) =>
        new(new Basis(Vector3.Up, pose.Yaw).Scaled(Vector3.One * pose.Size), new(pose.X, pose.Y, pose.Z));

    internal static Node3D Build()
    {
        GroundMaterial.bind(Stone);
        var root = new Node3D();
        foreach (var group in All.GroupBy(pose => (pose.Shape, Mathf.Floor(pose.X / Cell), Mathf.Floor(pose.Z / Cell))))
        {
            var poses = group.ToArray();
            var multi = new MultiMesh { TransformFormat = MultiMesh.TransformFormatEnum.Transform3D, Mesh = Shape(poses[0]), InstanceCount = poses.Length };
            for (int i = 0; i < poses.Length; i++) multi.SetInstanceTransform(i, Frame(poses[i]));
            root.AddChild(new MultiMeshInstance3D { Multimesh = multi, MaterialOverride = Stone, VisibilityRangeEnd = Reach });
        }
        return root;
    }
}
