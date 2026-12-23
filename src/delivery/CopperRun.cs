#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using System.Globalization;
using Slipcrest.Camera;
using Slipcrest.Delivery;

namespace Slipcrest.Runtime;

public partial class CopperRun : RefCounted
{
    // Demo district. A single distance field drives the tire-contact and shading
    // paths. The route is only bound on the regular, unshifted survey seed.
    public static readonly GArray KNOTS = Roads.LEGS;
    public static readonly GArray STOPS = new GArray { new Vector2(-214, -238), new Vector2(16, 42), new Vector2(338, 370), new Vector2(-484, 390) };
    public static readonly GArray LABEL = new GArray { "Copper Wells", "Redwind Mill", "Iron Cut", "Six Pack" };
    public static readonly GArray PLAN = new GArray { 1, 2, 0 };
    public static readonly GArray WORK = new GArray { "Fit the pump belt", "Collect the ore samples", "Deliver the samples" };
    public static readonly GArray REST = new GArray { "Wind pump running", "Samples on board", "Shift complete" };
    public static readonly GArray STARTS = new GArray { new Vector2(-214, -265), new Vector2(15, 16), new Vector2(338, 337), new Vector2(-484, 390) };
    public const double HOLD = 1.18;

    public static DeliveryRoute create()
    {
        DeliveryRoute route = new DeliveryRoute();
        route.Build(KNOTS, STOPS.Select(item => item.AsVector2()).ToArray(), PLAN.Select(item => item.AsInt32()).ToArray(), REST.Select(item => item.AsString()).ToArray());
        return route;
    }

    public static void attach(DeliveryRoute route, RideGame game)
    {
        game.sand.haul = route;
        foreach (Variant fieldValue in game.fields)
        {
            GroundMesh field = fieldValue.As<GroundMesh>();
            foreach (ShaderMaterial mat in new ShaderMaterial[] { field.material, field.gravel, field.drift })
            {
                mat.SetShaderParameter("haul_roads", true);
                mat.SetShaderParameter("road_map", route.Texture());
            }
        }
    }

    public static void tick(DeliveryRoute route, RideGame game, double dt)
    {
        route.Tick(game.riders[0].As<Machine>().physics, game.sand.soil, dt, game.session.playing ? ((RoomRide)game.session).riders : null);
    }

    public static void drop(DeliveryRoute route, RideGame game, int which)
    {
        game.clear_fall(0);
        game.riders[0].As<Machine>().spawn(STARTS[which].AsVector2());
        game.cameras[0].As<ChaseCamera>().initialized = false;
        route.Drop(which == 3, game.riders[0].As<Machine>().p.Z, LABEL[which].AsString());
    }

    public static string objective(DeliveryRoute r)
    {
        if (r.sprint)
        {
            if (r.passed < 6)
            {
                return string.Format(CultureInfo.InvariantCulture, "Six Pack    /    {0} of 6 jumps    /    {1:F1} s air", r.passed, r.air);
            }
            return string.Format(CultureInfo.InvariantCulture, "Six Pack complete   /   {0:F1} s air", r.air);
        }
        if (r.stage == 3)
        {
            return "Shift complete    /    Map for another run";
        }
        return WORK[r.stage].AsString() + "    /    " + LABEL[r.target()].AsString();
    }
}
