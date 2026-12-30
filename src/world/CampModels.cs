using Godot;

namespace Slipcrest.Runtime;

/// <summary>Tents and masts built by tools/camp.py, buildings by tools/town.py
/// and the oryx by tools/oryx.py.
/// Every camp shares these meshes, and each accent colour has its own canvas
/// material.</summary>
internal static class CampModels
{
    private static readonly Dictionary<string, Mesh> Shapes = [];
    private static readonly Dictionary<(string, Color), Mesh> Dressed = [];
    private static readonly Dictionary<Color, ShaderMaterial> Canvas = [];
    private static readonly Lazy<ShaderMaterial> Gear = new(() => Weathered("gear")), Siding = new(() =>
    {
        var siding = Weathered("siding");
        siding.SetShaderParameter("scans", GD.Load<CompressedTexture2DArray>("res://assets/ground/town.png"));
        siding.SetShaderParameter("signs", GD.Load<Texture2D>("res://assets/ground/town_signs.png"));
        return siding;
    }), Glass = new(() => Weathered("window")), Drift = new(() => Weathered("drift"));
    private static float _dusk;

    internal static Mesh Get(string name, Color accent)
    {
        if (Dressed.TryGetValue((name, accent), out var ready)) return ready;
        var mesh = (Mesh)Shape("camp", name).Duplicate();
        // Hardware is the last surface. Only tents have canvas in front of it.
        int last = mesh.GetSurfaceCount() - 1;
        if (last > 0) mesh.SurfaceSetMaterial(0, Cloth(accent));
        mesh.SurfaceSetMaterial(last, Gear.Value);
        return Dressed[(name, accent)] = mesh;
    }

    /// <summary>A model from tools/town.py, which names each surface after its shader.</summary>
    internal static Mesh Building(string name)
    {
        var mesh = (ArrayMesh)Shape("town", name);
        for (int i = 0; i < mesh.GetSurfaceCount(); i++)
            mesh.SurfaceSetMaterial(i, mesh.SurfaceGetName(i) switch
            {
                "window" => Glass.Value,
                "drift" => Drift.Value,
                _ => Siding.Value
            });
        return mesh;
    }

    /// <summary>Light the lamps, the signs and the rooms behind the windows.</summary>
    internal static void Dusk(float amount)
    {
        if (amount == _dusk) return;
        _dusk = amount;
        Siding.Value.SetShaderParameter("dusk", amount);
    }

    internal static Mesh Shape(string file, string name)
    {
        if (Shapes.TryGetValue(name, out var ready)) return ready;
        var source = GD.Load<PackedScene>($"res://assets/ground/{file}.glb").Instantiate();
        foreach (var child in source.FindChildren("*", "MeshInstance3D", true, false))
            Shapes[child.Name.ToString()] = ((MeshInstance3D)child).Mesh;
        source.Free();
        return Shapes[name];
    }

    private static ShaderMaterial Cloth(Color accent)
    {
        if (Canvas.TryGetValue(accent, out var ready)) return ready;
        var cloth = Weathered("canvas");
        cloth.SetShaderParameter("accent", accent);
        return Canvas[accent] = cloth;
    }

    private static ShaderMaterial Weathered(string name)
    {
        var material = new ShaderMaterial { Shader = GD.Load<Shader>($"res://shaders/{name}.gdshader") };
        material.SetShaderParameter("grain", GD.Load<Texture2D>("res://assets/sand/grain.jpg"));
        return material;
    }
}
