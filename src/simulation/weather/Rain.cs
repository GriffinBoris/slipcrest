using Slipcrest.Simulation.Terrain;
using static System.Math;

namespace Slipcrest.Simulation.Weather;

/// <summary>
/// The rain over the island at one moment: the few showers that fall or still dry, kept from tick
/// to tick so that a wheel can ask for its own spot. It follows from the shared sky time and the
/// seed alone, so every rider, late joiner and replayed tick finds the same.
/// </summary>
internal sealed class Rain
{
    /// <summary>As long as one shower takes to cross the island and dry, no more than this many storms begin.</summary>
    internal const int Most = 3;
    private readonly Shower[] _showers = new Shower[Most];
    private (int Pass, long Seed, bool Monsoon) _from;
    private int _count;

    /// <summary>The second all of this is asked for.</summary>
    internal double Now { get; private set; }
    /// <summary>The newest one first.</summary>
    internal ReadOnlySpan<Shower> Showers => _showers.AsSpan(0, _count);

    /// <summary>Move on to a second. Returns whether other showers are out than before.</summary>
    internal bool Gather(double seconds, long seed, bool roaming, bool monsoon)
    {
        Now = seconds;
        int pass = monsoon ? Shower.PassAt(seconds) : roaming ? StormFront.PassAt(seconds, seed) : 0;
        if (_from == (pass, seed, monsoon)) return false;
        _from = (pass, seed, monsoon);
        _count = 0;
        for (int i = pass; i > Max(0, pass - Most); i--)
        {
            var shower = monsoon ? Shower.Everywhere(i, seed) : Shower.Behind(i, seed);
            if (shower.Peak > 0) _showers[_count++] = shower;
        }
        return true;
    }

    /// <summary>Whether any has fallen here that is not dry yet.</summary>
    internal bool Fallen(double x, double z)
    {
        foreach (ref readonly var shower in Showers)
            if (shower.Age(x, z, Now) is > 0 and var age && age < shower.Long + Shower.Longest) return true;
        return false;
    }

    /// <summary>Whether any falls or still dries within so many metres of a spot.</summary>
    internal bool Near(double x, double z, double reach)
    {
        double ahead = reach / StormFront.Speed;
        foreach (ref readonly var shower in Showers)
            if (shower.Age(x, z, Now) is var age && age > -ahead && age < shower.Long + Shower.Longest + ahead
                && Abs(x * shower.Z - z * shower.X - shower.Centre) < shower.Wide + reach) return true;
        return false;
    }

    /// <summary>Millimetres an hour that fall here now.</summary>
    internal double Rate(double x, double z)
    {
        double rate = 0;
        foreach (ref readonly var shower in Showers)
            if (shower.Age(x, z, Now) is > 0 and var age && age < shower.Long) rate += shower.Swells(age) * shower.Strength(x, z);
        return rate;
    }

    /// <summary>How dark the clouds are over a spot, from 0 to 1.</summary>
    internal double Cover(double x, double z)
    {
        double dark = 0;
        foreach (ref readonly var shower in Showers) dark = Max(dark, shower.Cover(x, z, Now));
        return dark;
    }

    /// <summary>Millimetres that are still in ground which dries in so many seconds.</summary>
    internal double Kept(double x, double z, double life) => Kept(x, z, life, Now);
    internal double Kept(double x, double z, double life, double seconds)
    {
        double sum = 0;
        foreach (ref readonly var shower in Showers)
            if (shower.Age(x, z, seconds) is > 0 and var age && age < shower.Long + life) sum += shower.Kept(age, life) * shower.Strength(x, z);
        return sum;
    }

    /// <summary>The last lightning.</summary>
    internal Lightning Struck
    {
        get
        {
            var last = new Lightning(double.NegativeInfinity, 0, 0);
            foreach (ref readonly var shower in Showers)
                if (shower.Struck(Now) is var bolt && bolt.Time > last.Time) last = bolt;
            return last;
        }
    }
}
