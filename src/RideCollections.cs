using Godot;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

internal static class RideCollections
{
    internal static GArray ToValues<[MustBeVariant] T>(T[] items) => new(items.Select(item => Variant.From(item)));
    internal static void Append<T>(ref T[] buffer, T item)
    {
        Array.Resize(ref buffer, buffer.Length + 1);
        buffer[^1] = item;
    }
    internal static void AppendRange<T>(ref T[] buffer, T[] items)
    {
        var offset = buffer.Length;
        Array.Resize(ref buffer, offset + items.Length);
        items.CopyTo(buffer, offset);
    }
    internal static Variant PopAt(GArray values, int index)
    {
        var item = values[index];
        values.RemoveAt(index);
        return item;
    }
    internal static void SortBy<[MustBeVariant] T>(GArray values, Func<T, T, bool> less)
    {
        var items = values.Select(v => v.As<T>()).ToArray();
        Array.Sort(items, (a, b) => less(a, b) ? -1 : less(b, a) ? 1 : 0);
        for (int i = 0; i < items.Length; i++)
            values[i] = Variant.From(items[i]);
    }
}
