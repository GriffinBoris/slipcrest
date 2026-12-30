#nullable disable
using Godot;
using System.Globalization;
using Slipcrest.Camera;

namespace Slipcrest.Runtime;

public partial class RearView : RefCounted
{
    // The rear camera reuses the terrain and the near-field vehicle layers.
    // Request a frame only while the cockpit display is actually visible.
    public SubViewport view;
    public Camera3D camera;
    public double wait = 0.0;

    public void reset()
    {
        if (GodotObject.IsInstanceValid(view))
        {
            view.QueueFree();
        }
        view = null;
        camera = null;
        wait = 0.0;
    }

    public void sync(RideGame g, double dt, bool watching)
    {
        Machine m = g.riders[0].As<Machine>();
        if (g.prefs.values[9].AsInt32() == 0 || g.active != 1 || watching || !m.caged() || g.cameras[0].As<ChaseCamera>().mode != 2 || g.Look[0].Rear || m.disabled > 0.0 || !g.hud)
        {
            if (view != null)
            {
                reset();
            }
            return;
        }
        wait -= dt;
        if (wait > 0.0)
        {
            return;
        }
        wait = .05;
        Render(g, m);
    }

    internal void Render(RideGame g, Machine m)
    {
        if (view == null)
        {
            view = new SubViewport();
            view.Size = new Vector2I(432, 126);
            view.World3D = g.views[0].As<SubViewport>().World3D;
            g.AddChild(view);
            camera = new Camera3D();
            camera.CullMask = (uint)(1 | 2 | 8 | 16);
            camera.Far = 270.0f;
            camera.Fov = 34.0f;
            view.MeshLodThreshold = 3.0f;
            view.AddChild(camera);
            camera.Current = true;
        }
        camera.GlobalTransform = new Transform3D(m.basis, m.p + m.basis * new Vector3(0.0f, .91f, -2.67f));
        camera.RotateObjectLocal(Vector3.Right, -.11f);
        view.RenderTargetUpdateMode = SubViewport.UpdateMode.Once;
    }

    public void draw(Node2D ui, Vector2 size)
    {
        if (view == null)
        {
            return;
        }
        Machine m = ui.Get("game").As<RideGame>().riders[0].As<Machine>();
        double y = 18.0;
        double x = size.X * .5 - 147.0;
        ui.Call("box", x - 6.0, y - 5.0, 306.0, 96.0, ui.Get("INK").AsColor());
        ui.DrawTextureRect(view.GetTexture(), new Rect2((float)x, (float)y, -294.0f, 86.0f), false);
        ui.Call("box", x, y + 86.0, 294.0 * Math.Clamp(m.rpm / 10250.0, 0.0, 1.0), 4.0, m.rpm > 9000.0 ? ui.Get("YELLOW").AsColor() : ui.Get("CYAN").AsColor());
        ui.Call("txt", new Vector2((float)(x + 285.0), (float)(y + 76.0)), string.Format(CultureInfo.InvariantCulture, "G{0}   {1:D4} RPM", m.gear, (int)Math.Round((double)m.rpm, MidpointRounding.AwayFromZero)), 17, ui.Get("PAPER").AsColor(), ui.Get("DISPLAY").As<Font>(), 2, 3);
    }
}
