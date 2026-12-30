using Godot;
using System.Reflection;

namespace Slipcrest.Runtime;

// Godot 4.7 can lose the script between looking it up for a new RefCounted
// and binding its managed instance if the last old instance is finalized.
// Keep one resource per script for the tree's lifetime, never the instances.
public partial class ScriptRoots : Node
{
    private readonly List<Script> _scripts = [];

    public ScriptRoots()
    {
        var assembly = typeof(ScriptRoots).Assembly;
        foreach (var type in assembly.GetCustomAttribute<AssemblyHasScriptsAttribute>()!.ScriptTypes ?? assembly.GetTypes())
        {
            if (type.IsAbstract || !type.IsSubclassOf(typeof(RefCounted))) continue;
            if (type.GetCustomAttribute<ScriptPathAttribute>(false)?.Path is not { } path || !path.StartsWith("res://src/")) continue;
            _scripts.Add(GD.Load<Script>(path) ?? throw new InvalidDataException(path));
        }
    }
}
