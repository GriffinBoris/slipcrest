using Godot;

namespace Slipcrest.Rendering.Effects;

/// <summary>One MultiMesh and the numbers it is drawn from: three rows of a transform,
/// a colour and four custom values for each instance. A replay keeps copies of them.</summary>
public sealed partial class SprayBatch : MultiMeshInstance3D
{
    internal const int Stride = 20;
    private readonly float[] _data;
    public int Count { get; private set; }

    /// <summary>The numbers alone, for a frame that is kept or drawn later.</summary>
    internal sealed class Rows
    {
        internal float[] Data = [];
        internal int Count;

        internal Span<float> Add()
        {
            if ((Count + 1) * Stride > Data.Length) Array.Resize(ref Data, Data.Length + 32 * Stride);
            return Data.AsSpan(Count++ * Stride, Stride);
        }

        internal void CopyFrom(Rows source)
        {
            int length = source.Count * Stride;
            if (Data.Length < length) Data = new float[(length + 639) / 640 * 640];
            source.Data.AsSpan(0, length).CopyTo(Data);
            Count = source.Count;
        }
    }

    // Godot needs a constructor without arguments.
    public SprayBatch() : this(1, null, null) { }

    internal SprayBatch(int capacity, Mesh? mesh, Material? material)
    {
        _data = new float[capacity * Stride];
        Multimesh = new MultiMesh
        {
            TransformFormat = MultiMesh.TransformFormatEnum.Transform3D, UseColors = true, UseCustomData = true,
            Mesh = mesh, InstanceCount = capacity, VisibleInstanceCount = 0
        };
        MaterialOverride = material;
        CastShadow = ShadowCastingSetting.Off;
        CustomAabb = new(Vector3.One * -50000, Vector3.One * 100000);
    }

    /// <summary>The same instances again, for the shade that they cast.</summary>
    internal MultiMeshInstance3D Shade(string shader) => new()
    {
        Multimesh = Multimesh, CustomAabb = CustomAabb, CastShadow = ShadowCastingSetting.ShadowsOnly,
        MaterialOverride = new ShaderMaterial { Shader = GD.Load<Shader>(shader) }
    };

    internal bool Full => Count * Stride == _data.Length;
    internal void Clear() => Count = 0;
    internal Span<float> Add() => _data.AsSpan(Count++ * Stride, Stride);

    internal static void Place(Span<float> row, in Basis b, Vector3 at)
    {
        (row[0], row[1], row[2], row[3]) = (b.X.X, b.Y.X, b.Z.X, at.X);
        (row[4], row[5], row[6], row[7]) = (b.X.Y, b.Y.Y, b.Z.Y, at.Y);
        (row[8], row[9], row[10], row[11]) = (b.X.Z, b.Y.Z, b.Z.Z, at.Z);
    }

    internal static void Paint(Span<float> row, Color colour, float a, float b, float c, float d)
    {
        (row[12], row[13], row[14], row[15]) = (colour.R, colour.G, colour.B, colour.A);
        (row[16], row[17], row[18], row[19]) = (a, b, c, d);
    }

    /// <summary>One cloud of dust as an upright card. Its density is an optical depth and
    /// its age runs from 0 to 1.</summary>
    internal static void Puff(Span<float> row, Vector3 at, double width, double height, Color colour, double seed, double spread, double age, double density)
    {
        Place(row, Basis.FromScale(new((float)width, (float)height, 1)), at);
        Paint(row, colour, (float)seed, (float)spread, (float)age, (float)density);
    }

    internal static SprayBatch Clouds(int capacity, int order = 7)
    {
        var material = WheelSpray.Material("dust", order);
        material.SetShaderParameter("billow", GD.Load<Texture2D>("res://assets/sky/billow.png"));
        return new(capacity, new QuadMesh(), material);
    }

    /// <summary>Two values from 0 to 1 in one number. The shaders undo it with ends().</summary>
    internal static float Pair(double a, double b) =>
        (float)(Math.Round(Math.Clamp(a, 0, 1) * 4095) * 4096 + Math.Round(Math.Clamp(b, 0, 1) * 4095));

    /// <summary>Four coarse ones. The shaders undo it with quarters().</summary>
    internal static float Four(float a, float b, float c, float d)
    {
        static float Step(float x) => MathF.Round(Math.Clamp(x, 0, 1) * 63);
        return ((Step(a) * 64 + Step(b)) * 64 + Step(c)) * 64 + Step(d);
    }

    internal void Draw()
    {
        if (Count > 0) Multimesh.Buffer = _data;
        Multimesh.VisibleInstanceCount = Count;
    }

    internal void Save(Rows copy)
    {
        int length = Count * Stride;
        if (copy.Data.Length < length) copy.Data = new float[(length + 639) / 640 * 640];
        _data.AsSpan(0, length).CopyTo(copy.Data);
        copy.Count = Count;
    }

    /// <summary>Draws a recorded frame. The next one of the ride replaces it.</summary>
    internal void Show(Rows copy)
    {
        Count = Math.Min(copy.Count, _data.Length / Stride);
        copy.Data.AsSpan(0, Count * Stride).CopyTo(_data);
        Draw();
    }
}
