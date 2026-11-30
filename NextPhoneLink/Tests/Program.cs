using NextPhoneLink;
var folder = Path.Combine(Path.GetTempPath(), Guid.NewGuid().ToString());
Directory.CreateDirectory(folder);
try {
    var path = Path.Combine(folder, "items.json"); var store = new LinkStore(path);
    var a = "00000000-0000-0000-0000-000000000001"; var b = "00000000-0000-0000-0000-000000000002";
    var id = "10000000-0000-0000-0000-000000000001";
    var first = new LinkItem(id, "iPhone", 1, a, false); var rival = new LinkItem(id, "Windows", 1, b, false);
    void Check(bool ok) { if (!ok) throw new Exception("Assertion failed"); }
    Check(store.Merge(new[]{first}).Single() == first);
    Check(store.Merge(new[]{rival}).Single() == rival);
    Check(store.Merge(new[]{first}).Single() == rival);
    store.Save(a, null, "New offline item", false); Check(store.Snapshot().Length == 2);
    store.Save(a, id, "", true); Check(store.Merge(new[]{first}).Single(i => i.Id == id).Deleted);
    Check(new LinkStore(path).Snapshot().SequenceEqual(store.Snapshot()));
    Console.WriteLine("6 Windows model assertions passed");
} finally { Directory.Delete(folder, true); }
