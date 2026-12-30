#nullable disable
using Godot;
using GArray = Godot.Collections.Array;
using static Slipcrest.Runtime.RideCollections;

namespace Slipcrest.Runtime;

public partial class GroundMaterial : RefCounted
{
    // Imported independently per layer to avoid mip bleed. Share these resources
    // across every rider, including both halves of a local split-screen game.
    public static readonly TextureLayered AGGREGATE = GD.Load<TextureLayered>("res://assets/ground/aggregate.png");
    public static readonly TextureLayered RELIEF = GD.Load<TextureLayered>("res://assets/ground/relief.png");
    public static readonly TextureLayered COAST = GD.Load<TextureLayered>("res://assets/ground/coast.png");
    // Load the small, shared shader programs with the rest of the terrain.
    // The much larger tree meshes and foliage atlases stream only at the coast.
    internal static readonly ShaderMaterial Branches = new() { Shader = GD.Load<Shader>("res://shaders/woodland.gdshader") };
    internal static readonly ShaderMaterial DistantTrees = new() { Shader = GD.Load<Shader>("res://shaders/treeline.gdshader") };
    // A bounded set of nearby column bases feeds each view. Rebuild only when
    // the field crosses a 32 m cell or the set of streamed landmarks changes.
    public const int LIMIT = 24;
    public Vector2I region = new Vector2I(int.MaxValue, int.MaxValue);
    public int revision = -2;
    public int seed_id = -2;
    public int count = -1;

    public static void bind(ShaderMaterial material)
    {
        material.SetShaderParameter("aggregate_map", AGGREGATE);
        material.SetShaderParameter("relief_map", RELIEF);
    }

    public void update(DesertMap chart, Vector3 center, ShaderMaterial bed, ShaderMaterial gravel)
    {
        Vector2I key = new Vector2I((int)Math.Floor((double)(center.X / 32.0)), (int)Math.Floor((double)(center.Z / 32.0)));
        int rev = chart != null ? chart.revision : -1;
        if (rev == revision && key == region && (chart == null || seed_id == chart.world_seed))
        {
            return;
        }
        region = key;
        revision = rev;
        Vector2 origin = ((Vector2)key + new Vector2(.5f, .5f)) * 32.0f;
        Vector4[] bases = Array.Empty<Vector4>();
        if (chart != null)
        {
            seed_id = chart.world_seed;
            foreach (Variant siteValue in new GArray(chart.active.Values))
            {
                DesertSite site = siteValue.As<DesertSite>();
                if (site.rocks.Length == 0 || origin.DistanceSquaredTo(site.center) > 144.0 * 144.0)
                {
                    continue;
                }
                foreach (var (kind, frame) in site.Landmarks)
                {
                    float scale = frame.Basis.X.Length();
                    if (kind == "arch")
                    {
                        foreach (double side in new double[] { -1.0, 1.0 })
                        {
                            column(ref bases, origin, frame * new Vector3((float)(side * 13.4), 0.0f, 0.0f), 7.3 * scale);
                            column(ref bases, origin, frame * new Vector3((float)(side * 20.8), 0.0f, 0.0f), 5.7 * scale);
                        }
                    }
                    else if (kind == "spire")
                    {
                        column(ref bases, origin, frame.Origin, 6.7 * scale);
                    }
                    else if (kind == "stone")
                    {
                        column(ref bases, origin, frame.Origin, 1.16 * scale);
                        column(ref bases, origin, frame * new Vector3(1.62f, 0, .42f), .70 * scale);
                    }
                }
            }
        }
        if (bases.Length == 0 && count == 0)
        {
            return;
        }
        // Full size is required by Godot for a uniform array.
        Array.Sort(bases, (a, b) => a.X.CompareTo(b.X));
        count = Math.Min(LIMIT, bases.Length);
        Array.Resize(ref bases, LIMIT);
        foreach (ShaderMaterial mat in new ShaderMaterial[] { bed, gravel })
        {
            mat.SetShaderParameter("column_count", count);
            mat.SetShaderParameter("columns", bases);
        }
    }

    public static void column(ref Vector4[] bases, Vector2 origin, Vector3 at, double radius)
    {
        float distance = origin.DistanceSquaredTo(new Vector2(at.X, at.Z));
        if (distance < 98.0 * 98.0)
        {
            Append(ref bases, new Vector4(distance, at.X, at.Z, (float)radius));
        }
    }
}
