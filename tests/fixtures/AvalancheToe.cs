#nullable disable

namespace Slipcrest.Runtime;

public partial class AvalancheToe : AvalanchePad
{
    public double obstacle = .0;

    public override double @base(double _x, double z)
    {
        return Math.Max(.0, -z * .59) + (z > .128 ? obstacle : .0);
    }
}
