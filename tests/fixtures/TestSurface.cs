namespace Slipcrest.Runtime;

/// <summary>Use the fixture's overridden sampling when the solver touches a new cell.</summary>
public abstract partial class TestSurface : Sand
{
    protected TestSurface() : base(customSurface: true) { }
}
