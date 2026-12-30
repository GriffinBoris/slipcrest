using Godot;
using Slipcrest.Rendering.Terrain;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class Sand
{
    // Compose the two large atlases from immutable survey bytes off thread.
    // Publish the finished images separately on the main thread.
    internal void Prepare(LoadingSteps steps)
    {
        Task<Image>? bed = null, light = null, slopes = null, detail = null;
        Task<Image[]>? rock = null;
        steps.Add("Surveying the coast", 2, () =>
        {
            if (region_height == null) bed = Task.Run(field.RegionHeightImage);
            if (region_layers == null) light = Task.Run(field.RegionLayersImage);
            if (grade == null) slopes = Task.Run(field.GradeImage);
            if (!Slabbed) rock = Task.Run(() => Slab.All.Select(slab => slab.Light(field)).ToArray());
            if (GroundMesh.sand_table == null) detail = Task.Run(SandDetail.TableImage);
        });
        steps.Add("Raising the dunes", 4, () => texture());
        steps.Add("Shaping the riverbeds", 4, () =>
        {
            if (bed == null) return true;
            if (!bed.IsCompleted) return false;
            using var image = bed.GetAwaiter().GetResult();
            region_height = ImageTexture.CreateFromImage(image);
            return true;
        });
        steps.Add("Lighting the canyons", 6, () =>
        {
            if (light == null) return true;
            if (!light.IsCompleted) return false;
            using var image = light.GetAwaiter().GetResult();
            region_layers = ImageTexture.CreateFromImage(image);
            RenderingServer.GlobalShaderParameterSet("ridge_atlas", region_layers);
            return true;
        });
        steps.Add("Sharpening the crests", 2, () =>
        {
            if (slopes == null) return true;
            if (!slopes.IsCompleted) return false;
            using var image = slopes.GetAwaiter().GetResult();
            grade = ImageTexture.CreateFromImage(image);
            return true;
        });
        steps.Add("Splitting the slickrock", 2, () =>
        {
            if (rock == null) return true;
            if (!rock.IsCompleted) return false;
            LoadSlabs(new(rock.GetAwaiter().GetResult()));
            return true;
        });
        steps.Add("Tracing the horizon", 2, () => shadow_texture());
        steps.Add("Tracing the reefs", 1, () => reef_texture());
        steps.Add("Shading the slopes", 2, () => relief_texture());
        steps.Add("Shaping the banks", 2, () => loam_texture());
        steps.Add("Setting the rock faces", 1, () => cliff_texture());
        steps.Add("Mapping the wind", 1, () => flow_texture());
        steps.Add("Preparing dusk", 2, () => twilight_texture());
        steps.Add("Shading the sand", 2, () =>
        {
            if (detail == null) return true;
            if (!detail.IsCompleted) return false;
            using var image = detail.GetAwaiter().GetResult();
            GroundMesh.sand_table = ImageTexture.CreateFromImage(image);
            return true;
        });
    }
}
