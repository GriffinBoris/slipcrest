#nullable disable
using Godot;
using Slipcrest.Simulation.Terrain;

namespace Slipcrest.Runtime;

public partial class HandlingPatch : TestSurface
{
    public double soft = .94;
    // What rain has made of it: the grip that is gone, and how firmly damp sand carries.
    public double slick, beach;
    public void Predict(Machine m) => m.physics.Predicting = true;

    public override double @base(double _x, double _z)
    {
        return 0.0;
    }

    public override Vector2 sheet(double _x, double _z)
    {
        return new Vector2(0.0f, (float)soft);
    }

    internal override Wash water(double _x, double _z, double _bed) => slick + beach > 0
        ? new(0, 0) { Moisture = .6, Slick = slick, Beach = beach } : default;
}
