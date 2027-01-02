using System.Runtime.InteropServices;
using Godot;
using Slipcrest.Audio;
using static System.MathF;

namespace Slipcrest.World;

// What can be heard of them: the wood as it breaks, and the crown as it comes down.
public partial class Deadfall
{
    /// <summary>A sound that begins in this frame, so many seconds into its clip.</summary>
    internal readonly record struct Sound(Clip Clip, Vector3 At, float Gain, float Rate, float From = 0);

    /// <summary>A tree on its way down. Body runs ahead of it until it lands, which takes as long
    /// as Left says, so that the rush of a crown begins early enough to end with the blow.</summary>
    private struct Crown
    {
        internal Rubble.Stone Body;
        internal int Tree;
        internal Clip Clip;
        internal float Left, Gain, Rate;
        internal bool Lands;
    }

    // A row of bushes does not rattle. So many seconds pass before the next one is heard.
    private const float Apart = .125f;
    // How many seconds ahead the longest rush of a crown begins.
    private const float Ahead = 3;
    private readonly List<Crown> _crowns = [];
    private int _crack, _snap, _crown;
    private float _din, _hush;

    /// <summary>All that begin in this frame.</summary>
    internal List<Sound> Sounds { get; } = [];
    /// <summary>How many crowns have yet to come down.</summary>
    internal int Crowns => _crowns.Count;

    // One of several takes, and never the same one twice in a row.
    private Clip Take(Clip first, int count, ref int last) => first + (last = (last + 1 + _rng.Next(count - 1)) % count);

    // How loud so many joules are. An ear hears the tenfold as half as much again.
    private static float Loud(float work) => .6f * Pow(work / 2500, .2f);

    // The wood breaks. The more of it does at a time, the quieter each one is.
    private void Crack(LandmarkSolids solids, int id, in Rubble.Stone stone)
    {
        ref readonly var tree = ref CollectionsMarshal.AsSpan(_trees)[id];
        ref readonly var whole = ref solids.Bodies[solids.Root(stone.Body)];
        float thick = 2 * tree.Foot.Radius, quiet = 1 / (1 + .35f * _din);
        bool bush = tree.Form == Bush;
        _din++;
        if (!bush || _hush <= 0)
            Sounds.Add(new(bush ? Take(Clip.Snap0, 3, ref _snap) : Take(Clip.Crack0, 3, ref _crack), stone.At,
                quiet * Loud((float)whole.Wood!.Work(2 * solids.Blocks[whole.First + whole.Count - 1].Radius)), Mathf.Remap(Mathf.Clamp(thick, .076f, .305f), .076f, .305f, 1.25f, .75f)));
        _hush = Apart;
        if (bush) return;
        // What its weight does on the way down. A dead trunk has no crown that rushes.
        ref readonly var body = ref solids.Bodies[stone.Body];
        float fall = body.Mass * 9.81f * (stone.At.Y - tree.Foot.Foot.Y);
        _crowns.Add(new() { Body = stone, Tree = id, Clip = tree.Form == Dead ? Clip.Sand_Hit : Take(Clip.Crown0, 2, ref _crown), Gain = .5f * quiet * Loud(fall), Rate = Mathf.Clamp(1.15f - .6f * thick, .75f, 1.1f) });
    }

    private void Foresee(Rubble rubble, float dt)
    {
        _din *= Exp(-dt);
        _hush -= dt;
        for (int i = _crowns.Count - 1; i >= 0; i--)
        {
            ref var crown = ref CollectionsMarshal.AsSpan(_crowns)[i];
            crown.Left -= dt;
            // One that leans on something solid comes to rest before its crown is down.
            if (!rubble.Stones[crown.Tree].Moves)
            {
                _crowns.RemoveAt(i);
                continue;
            }
            // Long steps find the moment of the blow within a few hundredths of a second.
            for (int step = 0; step < 3 && !crown.Lands && crown.Left < Ahead; step++)
            {
                rubble.Move(ref crown.Body, 1f / 30);
                crown.Left += 1f / 30;
                crown.Lands = Down(crown.Body);
            }
            // Where the blow lies in the clip.
            float blow = crown.Clip switch { Clip.Crown0 => .95f, Clip.Crown1 => 1.25f, _ => 0 };
            if (!crown.Lands || crown.Left * crown.Rate > blow) continue;
            Sounds.Add(new(crown.Clip, crown.Body.At, crown.Gain, crown.Rate, blow - crown.Left * crown.Rate));
            _crowns.RemoveAt(i);
        }
    }
}
