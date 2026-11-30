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
    var hub=new FileHub(Path.Combine(folder,"transfers"));var source=Path.Combine(folder,"sample.pdf");
    var payload=System.Text.Encoding.UTF8.GetBytes("file payload");File.WriteAllBytes(source,payload);hub.Add(source);
    var offer=hub.Handle(new("list")).Files!.Single();Check(hub.Handle(new("get",offer.Id)).Data!.SequenceEqual(payload));
    Check(hub.Handle(new("ack",offer.Id)).Error==null);Check(hub.Handle(new("list")).Files!.Length==0);
    var upload=offer with {Id=Guid.NewGuid().ToString()};
    Check(hub.Handle(new("put",upload.Id,upload,0,payload[..3])).Offset==3);
    Check(hub.Handle(new("put",upload.Id,upload,0,payload[..3])).Offset==3);
    Check(hub.Handle(new("put",upload.Id,upload,3,payload[3..])).Offset==payload.Length);
    var output=Path.Combine(folder,"received.pdf");hub.Export(upload.Id,output);Check(File.ReadAllBytes(output).SequenceEqual(payload));
    Check(hub.Handle(new("get","../bad")).Error!=null);
    Console.WriteLine("8 file protocol assertions passed");
    var chosen=Path.Combine(folder,"chosen");Directory.CreateDirectory(chosen);
    var settings=new ReceiveFolder(Path.Combine(folder,"settings.json"));settings.Set(chosen);
    Check(new ReceiveFolder(Path.Combine(folder,"settings.json")).Folder==chosen);
    File.WriteAllText(Path.Combine(chosen,upload.Name),"original");
    var automatic=hub.AutoSaveCompleted(settings.Folder);Check(automatic.Saved==1 && automatic.Error==null);
    var saved=hub.Rows().Single(r=>r.Id==upload.Id);Check(saved.Progress=="Saved automatically"&&saved.SavedPath!=null);
    Check(File.ReadAllBytes(saved.SavedPath!).SequenceEqual(payload));Check(File.ReadAllText(Path.Combine(chosen,upload.Name))=="original");
    Check(hub.AutoSaveCompleted(settings.Folder).Saved==0);
    Check(new FileHub(Path.Combine(folder,"transfers")).AutoSaveCompleted(settings.Folder).Saved==0);
    Console.WriteLine("7 automatic receive folder assertions passed");
    var renamed=hub.RenameReceived(upload.Id,"Reviewed sample.pdf");
    Check(renamed=="Reviewed sample.pdf");
    Check(File.ReadAllBytes(Path.Combine(chosen,renamed)).SequenceEqual(payload));
    Check(!File.Exists(saved.SavedPath!));
    var aliases=hub.Handle(new("renames")).Files!;
    Check(aliases.Single().Name==renamed&&aliases.Single().Id==upload.Id);
    Check(hub.Handle(new("put",upload.Id,upload,0,payload)).Offset==payload.Length);
    try{hub.RenameReceived(upload.Id,"../invalid.pdf");throw new Exception("Unsafe rename accepted");}catch(InvalidDataException){}
    Check(new FileHub(Path.Combine(folder,"transfers")).Rows().Single(x=>x.Id==upload.Id).Name==renamed);
    Console.WriteLine("7 synchronized rename assertions passed");
} finally { Directory.Delete(folder, true); }
