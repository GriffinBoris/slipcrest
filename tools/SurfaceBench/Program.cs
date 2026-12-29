using Arch.Core;
using Slipcrest.Simulation.Terrain;
using System.Diagnostics;
using System.Runtime.InteropServices;

// Query-only comparison. One batch represents a simulation tick. Setup,
// structural changes, wheel ordering and the Godot bridge are out of scope.
Console.WriteLine($"{RuntimeInformation.FrameworkDescription} {RuntimeInformation.ProcessArchitecture}");
foreach (var count in new[] {4, 40, 4000})
{
    using var world = World.Create();
    var points = new Point[count];
    var tires = new Contact[count];
    for (int i = 0; i < count; i++)
    {
        // Mix distant sand, shoreline, and two different submerged contacts.
        points[i] = new(i%4 == 0 ? 0 : Wash.X + i%32, Wash.Z - i%40, Wash.Level + .31 - .27*(i%4));
        tires[i] = new(i, 4 + i%17, .16 + i%3*.04, 0);
        world.Create(points[i], tires[i]);
    }
    var query = new QueryDescription().WithAll<Point, Contact>();
    void Packed()
    {
        for (int i=0; i<points.Length; i++) Evaluate(ref points[i], ref tires[i]);
    }
    void Ecs() => world.Query(in query, static (ref Point p, ref Contact t) => Evaluate(ref p, ref t));
    Action[] runs = [Packed,Ecs];
    int repeats = 2_000_000 / count;
    foreach (var run in runs)
        for (int n=0; n<repeats; n++) run();
    var timings = new double[2,9];
    long[] bytes = new long[2];
    for (int round=0; round<9; round++)
    {
        for (int slot=0; slot<2; slot++)
        {
            int k = (round + slot) % 2;
            long allocated = GC.GetAllocatedBytesForCurrentThread();
            long start = Stopwatch.GetTimestamp();
            for (int n=0; n<repeats; n++) runs[k]();
            timings[k,round] = Stopwatch.GetElapsedTime(start).TotalNanoseconds / repeats;
            bytes[k] += GC.GetAllocatedBytesForCurrentThread() - allocated;
        }
    }
    var seen = new bool[count];
    world.Query(in query, (ref Contact t) => {
        if (seen[t.Id] || t != tires[t.Id]) throw new Exception("Different contact results");
        seen[t.Id] = true;
    });
    if (seen.Contains(false) || tires[3].Drag <= 0) throw new Exception("Missing contacts");
    for (int k=0; k<2; k++)
    {
        double median = Enumerable.Range(0,9).Select(i=>timings[k,i]).Order().ElementAt(4);
        Console.WriteLine($"{count,5} contacts {(k==0?"array":" Arch")} {median,10:F1} ns/batch, {bytes[k]} bytes across measured calls");
    }
}

static void Evaluate(ref Point p, ref Contact c)
{
    var wash = Wash.Sample(p.X, p.Z, p.Bed);
    var wet = WheelImmersion.Measure(wash.Depth, p.Bed + .33, .33, c.Width, (c.Id & 1) == 0);
    var drag = wet.Drag(c.Speed, -.8, .32, 2100);
    c.Drag = -drag.Along + wash.Mud * .067 * 2100;
    c.Side = drag.Across;
    c.Lift = drag.Vertical + wet.Buoyancy;
}
record struct Point(double X, double Z, double Bed);
record struct Contact(int Id, double Speed, double Width, double Drag, double Side = 0, double Lift = 0);
