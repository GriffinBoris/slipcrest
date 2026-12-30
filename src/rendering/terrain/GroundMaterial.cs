#nullable disable
using Godot;

namespace Slipcrest.Runtime;

public partial class GroundMaterial : RefCounted
{
    // Imported independently per layer to avoid mip bleed. Share these resources
    // across every rider, including both halves of a local split-screen game.
    public static readonly TextureLayered AGGREGATE = GD.Load<TextureLayered>("res://assets/ground/aggregate.png");
    public static readonly TextureLayered RELIEF = GD.Load<TextureLayered>("res://assets/ground/relief.png");
    public static readonly TextureLayered COAST = GD.Load<TextureLayered>("res://assets/ground/coast.png");
    private static readonly Texture2D Hollows = GD.Load<Texture2D>("res://assets/ground/hollows.png");
    private static readonly Texture2D Clods = GD.Load<Texture2D>("res://assets/ground/clods.png");
    // Load the small, shared shader programs with the rest of the terrain.
    // The much larger tree meshes and foliage atlases stream only at the coast.
    internal static readonly ShaderMaterial Branches = new() { Shader = GD.Load<Shader>("res://shaders/woodland.gdshader") };
    // A bounded set of nearby column bases feeds each view. Rebuild only when
    // the field crosses a 32 m cell or the set of streamed landmarks changes.
    public const int LIMIT = 24;
    public Vector2I region = new Vector2I(int.MaxValue, int.MaxValue);
    public int revision = -2;
    private readonly List<Vector4> _bases = new(LIMIT);
    private readonly Vector4[] _columns = new Vector4[LIMIT];
    private static readonly StringName ColumnCount = "column_count", Columns = "columns";
    public int count = -1;

    public static void bind(ShaderMaterial material)
    {
        material.SetShaderParameter("aggregate_map", AGGREGATE);
        material.SetShaderParameter("relief_map", RELIEF);
        material.SetShaderParameter("hollow_map", Hollows);
        material.SetShaderParameter("clod_map", Clods);
    }

    public void update(DesertMap chart, Vector3 center, ShaderMaterial bed, ShaderMaterial gravel)
    {
        Vector2I key = new Vector2I((int)Math.Floor((double)(center.X / 32.0)), (int)Math.Floor((double)(center.Z / 32.0)));
        int rev = chart != null ? chart.revision : -1;
        if (rev == revision && key == region)
        {
            return;
        }
        region = key;
        revision = rev;
        Vector2 origin = ((Vector2)key + new Vector2(.5f, .5f)) * 32.0f;
        _bases.Clear();
        if (chart != null)
        {
            foreach (var site in chart.Sites.Values)
            {
                if (site.rocks.Length == 0 || origin.DistanceSquaredTo(site.center) > 144.0 * 144.0)
                {
                    continue;
                }
                foreach (var (kind, frame) in site.Landmarks)
                {
                    float scale = frame.Basis.X.Length();
                    if (kind == "arch")
                    {
                        for (int side = -1; side <= 1; side += 2)
                        {
                            Column(origin, frame * new Vector3((float)(side * 13.4), 0.0f, 0.0f), 7.3 * scale);
                            Column(origin, frame * new Vector3((float)(side * 20.8), 0.0f, 0.0f), 5.7 * scale);
                        }
                    }
                    else if (kind == "spire")
                    {
                        Column(origin, frame.Origin, 6.7 * scale);
                    }
                    else if (kind == "stone")
                    {
                        Column(origin, frame.Origin, 1.16 * scale);
                        Column(origin, frame * new Vector3(1.62f, 0, .42f), .70 * scale);
                    }
                }
            }
        }
        if (_bases.Count == 0 && count == 0)
        {
            return;
        }
        // Full size is required by Godot for a uniform array.
        _bases.Sort(static (a, b) => a.X.CompareTo(b.X));
        count = Math.Min(LIMIT, _bases.Count);
        _bases.CopyTo(0, _columns, 0, count);
        bed.SetShaderParameter(ColumnCount, count);
        gravel.SetShaderParameter(ColumnCount, count);
        using Variant columns = _columns;
        bed.SetShaderParameter(Columns, columns);
        gravel.SetShaderParameter(Columns, columns);
    }

    private void Column(Vector2 origin, Vector3 at, double radius)
    {
        float distance = origin.DistanceSquaredTo(new Vector2(at.X, at.Z));
        if (distance < 98.0 * 98.0)
        {
            _bases.Add(new Vector4(distance, at.X, at.Z, (float)radius));
        }
    }
}
