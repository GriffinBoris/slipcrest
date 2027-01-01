#nullable disable
using Godot;

namespace Slipcrest.Runtime;

/// <summary>Takes broken and absurdly bright pixels out of every view before glow and bounced light spread them.</summary>
public partial class PictureGuard : CompositorEffect
{
    private readonly Dictionary<Rid, Rid> _pictures = [];
    private RenderingDevice _device;
    private Rid _shader, _pipeline;

    public PictureGuard() => EffectCallbackType = EffectCallbackTypeEnum.PostTransparent;

    public override void _RenderCallback(int effectCallbackType, RenderData renderData)
    {
        if (_device == null)
        {
            _device = RenderingServer.GetRenderingDevice();
            _shader = _device.ShaderCreateFromSpirV(GD.Load<RDShaderFile>("res://shaders/picture_guard.glsl").GetSpirV());
            _pipeline = _device.ComputePipelineCreate(_shader);
        }
        // Let go of it here. The garbage collector would do so on a thread that may not free the pictures of a closed view.
        using var buffers = (RenderSceneBuffersRD)renderData.GetRenderSceneBuffers();
        Vector2I size = buffers.GetInternalSize();
        if (size.X == 0 || size.Y == 0) return;
        long list = _device.ComputeListBegin();
        _device.ComputeListBindComputePipeline(list, _pipeline);
        _device.ComputeListBindUniformSet(list, Bound(buffers.GetColorLayer(0, false)), 0);
        _device.ComputeListDispatch(list, (uint)(size.X + 7) / 8, (uint)(size.Y + 7) / 8, 1);
        _device.ComputeListEnd();
    }

    // A view gets a new picture when its size changes. The old binding goes with the old picture.
    private Rid Bound(Rid picture)
    {
        if (_pictures.TryGetValue(picture, out Rid set)) return set;
        foreach (Rid old in _pictures.Keys.Where(old => !_device.UniformSetIsValid(_pictures[old])).ToArray())
            _pictures.Remove(old);
        var image = new RDUniform { UniformType = RenderingDevice.UniformType.Image };
        image.AddId(picture);
        return _pictures[picture] = _device.UniformSetCreate([image], _shader, 0);
    }

    public override void _Notification(int what)
    {
        if (what == NotificationPredelete && _shader.IsValid) _device.FreeRid(_shader);
    }
}
