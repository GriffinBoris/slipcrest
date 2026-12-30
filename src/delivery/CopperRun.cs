#nullable disable
using Godot;
using System.Globalization;
using Slipcrest.Camera;
using Slipcrest.Delivery;

namespace Slipcrest.Runtime;

public partial class CopperRun : RefCounted
{
    // The task stops are at the machinery. Starts leave space to approach it.
    internal static readonly Vector2[] STOPS = [District.GARAGE, new(16, 42), District.MINE, District.PARK];
    internal static readonly Vector2[] STARTS =
        [District.GARAGE - new Vector2(0, 27), new(15, 16), District.MINE - new Vector2(0, 33), Places.Get(Places.Six).At];
    internal static readonly string[] LABEL =
        [Places.Get(Places.Wells).Name, "Redwind Mill", Places.Get(Places.Iron).Name, Places.Get(Places.Six).Name];
    internal static readonly int[] PLAN = [1, 2, 0];
    internal static readonly string[] WORK = ["Fit the pump belt", "Collect the ore samples", "Deliver the samples"];

    public static DeliveryRoute create()
    {
        DeliveryRoute route = new DeliveryRoute();
        route.Build(Roads.LEGS, STOPS, PLAN, ["Wind pump running", "Samples on board", "Shift complete"]);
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
        game.riders[0].As<Machine>().spawn(STARTS[which]);
        game.cameras[0].As<ChaseCamera>().initialized = false;
        route.Drop(which == 3, game.riders[0].As<Machine>().p.Z, LABEL[which]);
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
        return WORK[r.stage] + "    /    " + LABEL[r.target()];
    }
}
