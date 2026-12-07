using System.Text.Json;
using System.IO;
namespace NextPhoneLink;
public sealed record LinkItem(string Id, string Text, long Revision, string Author, bool Deleted)
{
    public bool Wins(LinkItem old) => Revision > old.Revision || (Revision == old.Revision && string.CompareOrdinal(Author, old.Author) > 0);
}
public sealed record Envelope(LinkItem[] Items);
public sealed class LinkStore
{
    public static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
    private readonly object gate = new();
    private readonly string path;
    private Dictionary<string, LinkItem> items;
    public event Action? Changed;
    public LinkStore(string path)
    {
        this.path = path;
        items = File.Exists(path) ? (JsonSerializer.Deserialize<Envelope>(File.ReadAllText(path), Json) ?? throw new InvalidDataException("Invalid local data")).Items.ToDictionary(x => x.Id) : new();
    }
    public LinkItem[] Snapshot() { lock (gate) return items.Values.OrderBy(x => x.Id, StringComparer.Ordinal).ToArray(); }
    private void Commit(Dictionary<string, LinkItem> next)
    {
        if (next.Count > 1000) throw new InvalidDataException("Item capacity exceeded");
        var temp = path + ".tmp";
        File.WriteAllText(temp, JsonSerializer.Serialize(new Envelope(next.Values.ToArray()), Json));
        File.Move(temp, path, true); items = next;
    }
    public static bool Valid(LinkItem? x) => x is not null && x.Id is not null && x.Author is not null && x.Text is not null &&
        Guid.TryParseExact(x.Id, "D", out _) && x.Id == x.Id.ToLowerInvariant() && Guid.TryParseExact(x.Author, "D", out _) && x.Author == x.Author.ToLowerInvariant() &&
        x.Revision > 0 && x.Revision < 1_000_000_000_000L && System.Text.Encoding.UTF8.GetByteCount(x.Text) <= 4096;
    public LinkItem[] Merge(LinkItem[] remote)
    {
        if (remote.Length > 1000 || remote.Any(x => !Valid(x))) throw new InvalidDataException("Invalid items");
        bool changed = false; LinkItem[] result;
        lock (gate)
        {
            var next = new Dictionary<string, LinkItem>(items);
            foreach (var x in remote) if (!next.TryGetValue(x.Id, out var old) || x.Wins(old)) { next[x.Id] = x; changed = true; }
            if (changed) Commit(next);
            result = items.Values.OrderBy(x => x.Id, StringComparer.Ordinal).ToArray();
        }
        if (changed) Changed?.Invoke(); return result;
    }
    public void Save(string author, string? id, string text, bool deleted)
    {
        lock (gate)
        {
            var x = new LinkItem(id ?? Guid.NewGuid().ToString(), deleted ? "" : text.Trim(), items.Values.Select(v => v.Revision).DefaultIfEmpty(0).Max() + 1, author, deleted);
            if (!Valid(x) || (!deleted && string.IsNullOrWhiteSpace(x.Text))) throw new InvalidDataException("Enter 1–4096 UTF-8 bytes");
            var next = new Dictionary<string, LinkItem>(items) { [x.Id] = x }; Commit(next);
        }
        Changed?.Invoke();
    }
}
