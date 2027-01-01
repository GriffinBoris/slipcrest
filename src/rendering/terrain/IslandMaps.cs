using Godot;
using Slipcrest.Runtime;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Rendering.Terrain;

/// <summary>The survey on the graphics card. Global shader parameters carry it, so
/// ground, water, plants, dust and models all read the same textures.</summary>
internal static class IslandMaps
{
    private static readonly Dictionary<string, Texture2D> Maps = [];
    internal static bool Ready { get; private set; }

    private static readonly (string Name, Func<Image> Draw)[] Plain =
    [
        ("island_height", Island.HeightImage), ("island_state", Island.StateImage), ("island_flow", Island.FlowImage),
        ("island_level", Island.LevelImage), ("island_shore", Island.ShoreImage), ("island_swell", Island.SwellImage), ("island_tint", Island.TintImage),
        ("sheet_height", Island.SheetHeightImage), ("sheet_tint", Island.SheetTintImage), ("sheet_brink", Walls.Brinks), ("island_walls", Walls.Map),
        ("carried_map", Drifts.Picture),
        ("loam_map", TerrainField.LoamImage), ("contact_bed", TerrainField.StonesImage)
    ];

    private static void Publish(string name, Image image)
    {
        Maps[name] = ImageTexture.CreateFromImage(image);
        RenderingServer.GlobalShaderParameterSet(name, Maps[name]);
        image.Dispose();
    }

    private static void Publish(Image[] images, params string[] names)
    {
        for (int i = 0; i < names.Length; i++) Publish(names[i], images[i]);
    }

    // Images are drawn off the main thread and handed to the card here, one step
    // of the loading screen at a time.
    internal static void Prepare(LoadingSteps steps)
    {
        if (Ready) return;
        RenderingServer.GlobalShaderParameterSet("sheet_area", Island.SheetArea);
        RenderingServer.GlobalShaderParameterSet("carried_place", Drifts.Place);
        Task<Image[]>? cover = null, light = null;
        steps.Add("Surveying the island", 2, () =>
        {
            cover = Task.Run(Island.CoverImages);
            light = Task.Run(Island.LightImages);
            Task.Run(Walls.Prepare);
        });
        foreach (var (name, draw) in Plain)
            steps.Add("Raising the island", 2, () => Publish(name, draw()));
        steps.Add("Spreading the sand", 3, () =>
        {
            if (!cover!.IsCompleted) return false;
            Publish(cover.GetAwaiter().GetResult(), "island_cover", "island_rock");
            return true;
        });
        steps.Add("Tracing the horizon", 6, () =>
        {
            if (!light!.IsCompleted) return false;
            Publish(light.GetAwaiter().GetResult(), "island_grade", "island_rim_a", "island_rim_b", "sheet_grade");
            Ready = true;
            return true;
        });
    }

    /// <summary>Draws the maps at once, for a scene without a loading screen.</summary>
    internal static void Ensure()
    {
        if (Ready) return;
        RenderingServer.GlobalShaderParameterSet("sheet_area", Island.SheetArea);
        RenderingServer.GlobalShaderParameterSet("carried_place", Drifts.Place);
        foreach (var (name, draw) in Plain) Publish(name, draw());
        Publish(Island.CoverImages(), "island_cover", "island_rock");
        Publish(Island.LightImages(), "island_grade", "island_rim_a", "island_rim_b", "sheet_grade");
        Ready = true;
    }
}
