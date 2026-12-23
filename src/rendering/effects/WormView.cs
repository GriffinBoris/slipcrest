#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using Slipcrest.Rendering.Effects;

namespace Slipcrest.Runtime;

public partial class WormView : Node3D
{
    public const int COUNT = 26;
    public MultiMesh plates = new MultiMesh();
    public MultiMesh claws = new MultiMesh();
    public MeshInstance3D head = new MeshInstance3D();
    public MultiMesh mist = new MultiMesh();
    public MultiMesh chunks = new MultiMesh();

    public void batch(Mesh mesh, MultiMesh multi, int count) => batch(mesh, multi, count, false);
    public void batch(Mesh mesh, MultiMesh multi, int count, bool dust)
    {
        MultiMeshInstance3D renderer = new MultiMeshInstance3D();
        multi.TransformFormat = MultiMesh.TransformFormatEnum.Transform3D;
        multi.UseCustomData = dust;
        multi.Mesh = mesh;
        multi.InstanceCount = count;
        multi.VisibleInstanceCount = 0;
        renderer.Multimesh = multi;
        if (dust)
        {
            renderer.CastShadow = GeometryInstance3D.ShadowCastingSetting.Off;
        }
        AddChild(renderer);
    }

    public override void _Ready()
    {
        new WormShell().build();
        head.Mesh = WormShell.pieces["crown"].As<Mesh>();
        AddChild(head);
        batch(WormShell.pieces["plate"].As<Mesh>(), plates, COUNT);
        batch(WormShell.pieces["hook"].As<Mesh>(), claws, 6);
        QuadMesh puff = new QuadMesh();
        ShaderMaterial dust = new ShaderMaterial();
        dust.Shader = GD.Load<Shader>("res://shaders/plume.gdshader");
        puff.Material = dust;
        batch(puff, mist, 140, true);
        SphereMesh clod = new SphereMesh();
        clod.RadialSegments = 5;
        clod.Rings = 1;
        StandardMaterial3D mat = new StandardMaterial3D();
        mat.AlbedoColor = new Color("b67e52");
        clod.Material = mat;
        batch(clod, chunks, 140);
    }

    public void display(GArray pose, Sand ground)
    {
        Visible = !(pose.Count == 0);
        if (Visible)
        {
            WormMotion.Draw(pose[0].AsDouble(), pose[1].AsVector3(), pose[2].AsVector3(), pose[3].AsDouble(), ground.soil, head, claws, plates, mist, chunks);
        }
    }
}
