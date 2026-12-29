using Godot;

namespace Slipcrest.Runtime;

/// <summary>A fixed band of wave impacts along the edge of the rock.
/// Both views and replay evaluate the airborne droplets at display time.</summary>
internal static class BreakerSpray
{
    private static MultiMesh? _impacts;

    private static MultiMesh Build()
    {
        const int stride = 7, components = 16;
        var bytes = Godot.FileAccess.GetFileAsBytes("res://assets/sand/spindrift.bin");
        if (bytes.Length == 0 || bytes.Length % (stride * sizeof(float)) != 0)
            throw new InvalidDataException("spindrift");
        var data = new float[bytes.Length / sizeof(float)];
        Buffer.BlockCopy(bytes, 0, data, 0, bytes.Length);
        int count = data.Length / stride * 2;
        var instances = new float[count * components];
        for (int index = 0; index < count; ++index)
        {
            int i = index / 2 * stride;
            int j = index * components;
            instances[j] = instances[j + 5] = instances[j + 10] = 1;
            instances[j + 3] = data[i];
            instances[j + 7] = data[i + 1];
            instances[j + 11] = data[i + 2];
            Array.Copy(data, i + 3, instances, j + 12, 4);
        }
        return new MultiMesh
        {
            TransformFormat = MultiMesh.TransformFormatEnum.Transform3D,
            UseCustomData = true,
            Mesh = new QuadMesh { Size = Vector2.One },
            InstanceCount = count,
            Buffer = instances
        };
    }

    internal static MultiMeshInstance3D Create(ShaderMaterial spray)
    {
        spray.Shader = GD.Load<Shader>("res://shaders/breaker_spray.gdshader");
        spray.RenderPriority = 1;
        return new MultiMeshInstance3D
        {
            Name = "BreakingSpray",
            CastShadow = GeometryInstance3D.ShadowCastingSetting.Off,
            Multimesh = _impacts ??= Build(),
            MaterialOverride = spray,
            CustomAabb = new Aabb(-65536, -3, -3072, 131072, 12, 768)
        };
    }
}
