using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
namespace NextPhoneLink;
public sealed record FileOffer(string Id,string Name,long Size,string Hash);
public sealed record FileRequest(string Op,string? Id=null,FileOffer? Offer=null,long Offset=0,byte[]? Data=null,int Limit=4096);
public sealed record FileReply(string? Error=null,long Offset=0,FileOffer[]? Files=null,byte[]? Data=null);
public sealed record FileEntry(FileOffer Offer,bool Outgoing,bool Confirmed=false,string? DisplayName=null,bool AiReviewed=false,bool Deleted=false,bool DeleteAck=false);
public sealed record FileRow(string Id,string Name,string Direction,string Progress,bool Available,string? SavedPath=null,long Size=0,DateTime? TimestampUtc=null){public string DateLabel=>TimestampUtc?.ToLocalTime().ToString("dd MMM yyyy HH:mm:ss",System.Globalization.CultureInfo.InvariantCulture)??"—";public string DateTooltip=>Direction=="Local folder"?"Last modified · local time: "+DateLabel:"Added to Next Phone Link on Windows · local time: "+DateLabel;public string TypeLabel=>Path.GetExtension(Name).TrimStart('.').ToUpperInvariant() is string ext&&ext.Length>0?ext[..Math.Min(4,ext.Length)]:"FILE";public string SizeLabel=>Size>=1073741824?$"{Size/1073741824.0:0.00} GB":Size>=1024*1024?$"{Size/1048576.0:0.0} MB":$"{Size/1024.0:0.#} KB";}
public sealed record AutoSaveResult(int Saved,string? Error);
public sealed class FileHub {
    public const long MaxSize=long.MaxValue; // total file length; frame limits remain bounded
    public const int Chunk=24*1024;
    public const int FastChunk=1024*1024;
    private readonly string root;
    private readonly object gate=new();
    public FileHub(string root){this.root=root;Directory.CreateDirectory(root);}
    private static bool ValidId(string? id)=>id!=null&&Guid.TryParseExact(id,"D",out _)&&id==id.ToLowerInvariant();
    private static bool Valid(FileOffer? o)=>o!=null&&ValidId(o.Id)&&o.Size>0&&o.Size<=MaxSize&&o.Name!=null&&o.Name.Length>0&&o.Name.Length<=180&&o.Name==Path.GetFileName(o.Name)&&!o.Name.Any(c=>char.IsControl(c)||"<>:\"/\\|?*".Contains(c))&&o.Name!="."&&o.Name!=".."&&o.Hash!=null&&o.Hash.Length==64&&o.Hash.All(c=>"0123456789abcdef".Contains(c));
    private string Dir(string id)=>ValidId(id)?Path.Combine(root,id):throw new InvalidDataException("Invalid ID");
    private string Blob(string id)=>Path.Combine(Dir(id),"payload");
    private string Part(string id)=>Path.Combine(Dir(id),"partial");
    private FileEntry? Entry(string id){var p=Path.Combine(Dir(id),"meta.json");return File.Exists(p)?JsonSerializer.Deserialize<FileEntry>(File.ReadAllText(p),LinkStore.Json):null;}
    private void Save(FileEntry entry){var dir=Dir(entry.Offer.Id);Directory.CreateDirectory(dir);var p=Path.Combine(dir,"meta.json");File.WriteAllText(p+".tmp",JsonSerializer.Serialize(entry,LinkStore.Json));File.Move(p+".tmp",p,true);}
    private FileEntry[] Entries()=>Directory.EnumerateDirectories(root).Select(Path.GetFileName).Where(ValidId).Select(x=>Entry(x!)).OfType<FileEntry>().ToArray();
    private static string Hash(string path){using var s=File.OpenRead(path);return Convert.ToHexString(SHA256.HashData(s)).ToLowerInvariant();}
    private static long Length(string p)=>File.Exists(p)?new FileInfo(p).Length:0;
    private int imports;
    public void Add(string path,bool fromSyncFolder=false){
        var info=new FileInfo(path);if(info.Length<=0)throw new InvalidDataException("Choose a non-empty file.");
        var id=Guid.NewGuid().ToString();var name=info.Name;
        if(!Valid(new FileOffer(id,name,info.Length,new string('a',64))))throw new InvalidDataException("Unsupported file name.");
        lock(gate){if(Entries().Count(e=>!e.Deleted&&e.Outgoing&&!e.Confirmed)+imports>=50)throw new InvalidDataException("Outgoing queue full.");imports++;}
        try{
            Directory.CreateDirectory(Dir(id));
            using(var input=File.OpenRead(path))using(var output=File.Create(Blob(id))){input.CopyTo(output,1024*1024);}
            var offer=new FileOffer(id,name,Length(Blob(id)),Hash(Blob(id)));
            if(!Valid(offer))throw new InvalidDataException("Invalid file metadata");
            lock(gate){
                if(fromSyncFolder&&Entries().Any(e=>e.Offer.Hash==offer.Hash&&e.Offer.Size==offer.Size)){Directory.Delete(Dir(id),true);return;}
                if(fromSyncFolder)WriteReceipt(id,Path.GetFullPath(path));
                Save(new FileEntry(offer,true));
            }
        }catch{try{Directory.Delete(Dir(id),true);}catch{}throw;}
        finally{lock(gate)imports--;}
    }
    private string Receipt(string id)=>Path.Combine(Dir(id),"saved-path.json");
    private string? SavedPath(string id){
        var path=Receipt(id);
        return File.Exists(path)?JsonSerializer.Deserialize<string>(File.ReadAllText(path)):null;
    }
    private void WriteReceipt(string id,string path){var receipt=Receipt(id);File.WriteAllText(receipt+".tmp",JsonSerializer.Serialize(path));File.Move(receipt+".tmp",receipt,true);}
    private readonly Dictionary<string,(long Size,DateTime Modified)> observed=new(StringComparer.OrdinalIgnoreCase);
    private readonly Dictionary<string,(long Size,DateTime Modified)> processed=new(StringComparer.OrdinalIgnoreCase);
    private string? observedFolder;
    private readonly Dictionary<string,DateTime> missingSince=new(StringComparer.Ordinal);
    public int ScanFolder(string folder,bool mirrorDeletes=false){
        if(!Directory.Exists(folder))return 0;
        lock(saveGate){
            if(!string.Equals(observedFolder,folder,StringComparison.OrdinalIgnoreCase)){observed.Clear();processed.Clear();observedFolder=folder;}
            if(mirrorDeletes)DetectMissing(folder);else missingSince.Clear();
            var live=new HashSet<string>(StringComparer.OrdinalIgnoreCase);int added=0;
            foreach(var path in Directory.EnumerateFiles(folder).Take(5000)){
                try{
                    var info=new FileInfo(path);var name=info.Name;
                    if(name.StartsWith(".")||name.StartsWith("~$")||name.EndsWith(".tmp",StringComparison.OrdinalIgnoreCase)||name.EndsWith(".part",StringComparison.OrdinalIgnoreCase)||(info.Attributes&(FileAttributes.ReparsePoint|FileAttributes.Hidden|FileAttributes.System))!=0||info.Length<=0||info.Length>MaxSize)continue;
                    live.Add(path);var stamp=(info.Length,info.LastWriteTimeUtc);
                    if(!observed.TryGetValue(path,out var last)||last!=stamp){observed[path]=stamp;continue;}
                    if(DateTime.UtcNow-info.LastWriteTimeUtc<TimeSpan.FromSeconds(2))continue;
                    if(added>=4||(processed.TryGetValue(path,out var done)&&done==stamp))continue;
                    string hash=Hash(path);
                    lock(gate){if(Entries().Any(e=>e.Offer.Hash==hash&&e.Offer.Size==info.Length)){processed[path]=stamp;continue;}}
                    Add(path,true);processed[path]=stamp;added++;
                }catch(IOException){}catch(UnauthorizedAccessException){}catch(InvalidDataException){}
            }
            foreach(var key in observed.Keys.Where(k=>!live.Contains(k)).ToArray())observed.Remove(key);
            foreach(var key in processed.Keys.Where(k=>!live.Contains(k)).ToArray())processed.Remove(key);
            return added;
        }
    }
    public (string Id,string Path,string Name)[] PendingAi(){
        lock(gate)return Entries().Where(e=>!e.Deleted&&!e.AiReviewed&&File.Exists(Blob(e.Offer.Id))&&(SavedPath(e.Offer.Id)==null||File.Exists(SavedPath(e.Offer.Id)))).OrderBy(e=>Directory.GetCreationTimeUtc(Dir(e.Offer.Id))).Select(e=>(e.Offer.Id,Blob(e.Offer.Id),e.DisplayName??e.Offer.Name)).ToArray();
    }
    public void MarkAiReviewed(string id){lock(gate){var e=Entry(id);if(e!=null)Save(e with{AiReviewed=true});}}
    private readonly object saveGate=new();
    private string? saveError;
    public AutoSaveResult AutoSaveCompleted(string? folder,bool includeOutgoing=false){
        lock(saveGate){
            if(string.IsNullOrWhiteSpace(folder)){lock(gate)saveError=null;return new(0,null);}
            FileEntry[] pending;
            lock(gate)pending=Entries().Where(e=>!e.Deleted&&(!e.Outgoing||includeOutgoing)&&File.Exists(Blob(e.Offer.Id))&&SavedPath(e.Offer.Id)==null).ToArray();
            int count=0;string? error=null;
            foreach(var entry in pending){
                var id=entry.Offer.Id;
                try{
                    var target=ReceiveFolder.SaveVerified(Blob(id),folder,entry.Offer with {Name=entry.DisplayName??entry.Offer.Name});
                    lock(gate){var receipt=Receipt(id);File.WriteAllText(receipt+".tmp",JsonSerializer.Serialize(target));File.Move(receipt+".tmp",receipt,true);}
                    count++;
                }catch(Exception ex){error=ex.Message;break;}
            }
            lock(gate)saveError=error;
            return new(count,error);
        }
    }
    public FileRow[] Rows(){lock(gate)return Entries().Where(e=>!e.Deleted).OrderByDescending(e=>Directory.GetCreationTimeUtc(Dir(e.Offer.Id))).Select(e=>new FileRow(e.Offer.Id,e.DisplayName??e.Offer.Name,e.Outgoing?"To iPhone":"From iPhone", e.Outgoing?(e.Confirmed?(e.DisplayName!=null?"AI renamed · delivered":"Delivered"):"Waiting / sending"):File.Exists(Blob(e.Offer.Id))?(SavedPath(e.Offer.Id)!=null?(e.DisplayName!=null?"Renamed · synced":"Saved automatically"):saveError!=null?"Received · save failed":"Received · waiting to save"):$"{(int)(100d*Length(Part(e.Offer.Id))/e.Offer.Size)}%",File.Exists(Blob(e.Offer.Id)),SavedPath(e.Offer.Id),e.Offer.Size,Directory.GetCreationTimeUtc(Dir(e.Offer.Id)))).ToArray();}
    public FileRow[] LiveRows(string? folder){
        lock(gate){
            var rows=Rows();
            if(string.IsNullOrWhiteSpace(folder)||!Directory.Exists(folder))return rows.Where(r=>r.SavedPath==null||File.Exists(r.SavedPath)).ToArray();
            var visible=rows.Where(r=>r.SavedPath==null || File.Exists(r.SavedPath)&&string.Equals(Path.GetDirectoryName(r.SavedPath),folder,StringComparison.OrdinalIgnoreCase)).ToList();
            var paths=new HashSet<string>(visible.Where(r=>r.SavedPath!=null).Select(r=>r.SavedPath!),StringComparer.OrdinalIgnoreCase);
            foreach(var path in Directory.EnumerateFiles(folder).Take(5000)){
                var info=new FileInfo(path);
                if(paths.Contains(path)||info.Name.StartsWith(".")||info.Name.StartsWith("~$")||info.Name.EndsWith(".tmp",StringComparison.OrdinalIgnoreCase)||info.Name.EndsWith(".part",StringComparison.OrdinalIgnoreCase)||(info.Attributes&(FileAttributes.Hidden|FileAttributes.System|FileAttributes.ReparsePoint))!=0)continue;
                visible.Add(new FileRow("local:"+path,info.Name,"Local folder","Local file",true,path,info.Length,info.LastWriteTimeUtc));
            }
            return SortRows(visible,0).ToArray();
        }
    }
    public static IEnumerable<FileRow> SortRows(IEnumerable<FileRow> rows,int mode)=>mode switch{
        1=>rows.OrderBy(r=>r.Name,StringComparer.OrdinalIgnoreCase).ThenByDescending(r=>r.TimestampUtc).ThenBy(r=>r.Id,StringComparer.Ordinal),
        2=>rows.OrderByDescending(r=>r.Size).ThenByDescending(r=>r.TimestampUtc).ThenBy(r=>r.Id,StringComparer.Ordinal),
        3=>rows.OrderBy(r=>r.TimestampUtc??DateTime.MaxValue).ThenBy(r=>r.Id,StringComparer.Ordinal),
        _=>rows.OrderByDescending(r=>r.TimestampUtc).ThenBy(r=>r.Id,StringComparer.Ordinal)
    };
    public (string Path,string Name) ReviewSource(string id){
        lock(gate){var e=Entry(id);if(e==null||e.Deleted||!File.Exists(Blob(id)))throw new InvalidDataException("Select a completed file.");return(Blob(id),e.DisplayName??e.Offer.Name);}
    }
    public string RenameReceived(string id,string requested){
        lock(saveGate)lock(gate){
            var e=Entry(id);if(e==null||!File.Exists(Blob(id)))throw new InvalidDataException("Select a completed file.");
            string old=e.DisplayName??e.Offer.Name;string name=ReceiveFolder.SafeName(requested.Trim());
            if(name!=requested.Trim()&&requested.IndexOfAny(new[]{'/','\\',':'})>=0)throw new InvalidDataException("Invalid filename.");
            if(!Valid(e.Offer with{Name=name})||!string.Equals(Path.GetExtension(name),Path.GetExtension(old),StringComparison.OrdinalIgnoreCase)||name!=ReceiveFolder.SafeName(name))throw new InvalidDataException("Invalid filename. Keep the original extension.");
            if(name==old){Save(e with{AiReviewed=true});return old;}
            var saved=SavedPath(id);string? target=null;
            if(saved!=null){
                if(!File.Exists(saved))throw new IOException("Previously saved file is missing; cannot safely rename it.");
                if(Hash(saved)!=e.Offer.Hash)throw new IOException("The saved file has changed; its current contents were preserved.");
                var folder=Path.GetDirectoryName(saved)!;
                var stem=Path.GetFileNameWithoutExtension(name);var ext=Path.GetExtension(name);
                for(int i=0;i<10000;i++){
                    var candidate=Path.Combine(folder,i==0?name:$"{stem} ({i}){ext}");
                    if(string.Equals(saved,candidate,StringComparison.OrdinalIgnoreCase)){target=saved;name=Path.GetFileName(saved);break;}
                    try{File.Move(saved,candidate,false);target=candidate;name=Path.GetFileName(candidate);break;}
                    catch(IOException)when(File.Exists(candidate)||Directory.Exists(candidate)){}
                }
                if(target==null)throw new IOException("No unused filename available.");
            }
            try{
                if(target!=null){var receipt=Receipt(id);File.WriteAllText(receipt+".tmp",JsonSerializer.Serialize(target));File.Move(receipt+".tmp",receipt,true);}
                Save(e with{DisplayName=name,AiReviewed=true});
            }catch{
                if(target!=null&&saved!=null&&target!=saved)try{File.Move(target,saved,false);File.WriteAllText(Receipt(id),JsonSerializer.Serialize(saved));}catch{}
                throw;
            }
            return name;
        }
    }
    // Standard shell FileDrop requires an actual named file, not the internal payload path.
    // Resolve linked metadata under both locks, so a concurrent rename/delete cannot select stale data.
    public string ResolveDragPath(FileRow row,string cacheRoot){
        if(row.Direction=="Local folder"){
            if(string.IsNullOrEmpty(row.SavedPath)||!File.Exists(row.SavedPath))throw new IOException("Local file is no longer available.");
            return Path.GetFullPath(row.SavedPath);
        }
        lock(saveGate)lock(gate){
            var e=Entry(row.Id);
            if(e==null||e.Deleted||!File.Exists(Blob(row.Id)))throw new InvalidDataException("Wait for the file to finish transferring.");
            var saved=SavedPath(row.Id);
            if(saved!=null){
                if(!File.Exists(saved))throw new IOException("The saved file is no longer available.");
                return Path.GetFullPath(saved);
            }
            var directory=Path.Combine(cacheRoot,Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(directory);
            try{return ReceiveFolder.SaveVerified(Blob(row.Id),directory,e.Offer with{Name=e.DisplayName??e.Offer.Name});}
            catch{try{Directory.Delete(directory,false);}catch{}throw;}
        }
    }
    // Shell consumers may read after the drag ends. Retain staged copies for seven days.
    public static void CleanDragExports(string cacheRoot){
        if(!Directory.Exists(cacheRoot)||(File.GetAttributes(cacheRoot)&FileAttributes.ReparsePoint)!=0)return;
        foreach(var directory in Directory.EnumerateDirectories(cacheRoot)){
            try{
                var info=new DirectoryInfo(directory);
                if(!Guid.TryParseExact(info.Name,"N",out _)||(info.Attributes&FileAttributes.ReparsePoint)!=0||info.LastWriteTimeUtc>=DateTime.UtcNow.AddDays(-7))continue;
                if(info.EnumerateDirectories().Any())continue;
                var files=info.EnumerateFiles().ToArray();
                if(files.Any(f=>(f.Attributes&FileAttributes.ReparsePoint)!=0||f.LastWriteTimeUtc>=DateTime.UtcNow.AddDays(-7)))continue;
                foreach(var file in files)file.Delete();
                info.Delete(false);
            }catch(IOException){}catch(UnauthorizedAccessException){}
        }
    }
    public void Export(string id,string target){lock(gate){if(Entry(id) is not {Deleted:false}||!File.Exists(Blob(id)))throw new InvalidDataException("Transfer not complete");File.Copy(Blob(id),target,true);}}
    // Only a completed linked file may be deleted. A durable tombstone prevents
    // re-download and is retained after acknowledgement. Internal payload remains
    // as a recovery copy; no unrelated paths are removed.
    public void DeleteLinked(string id){
        lock(saveGate)lock(gate){
            var e=Entry(id);
            if(e==null)throw new InvalidDataException("Select a linked file, not an unshared local file.");
            if(e.Deleted)return;
            if(!File.Exists(Blob(id))||(e.Outgoing&&!e.Confirmed))throw new InvalidDataException("Wait until transfer is complete.");
            var path=SavedPath(id);
            if(path!=null&&File.Exists(path)){
                if((File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0||Hash(path)!=e.Offer.Hash)throw new IOException("The local file has changed; it was preserved.");
                File.Delete(path);
            }
            Save(e with{Deleted=true,DeleteAck=false});
        }
    }
    private void DetectMissing(string folder){
        lock(gate){
            var candidates=Entries().Where(e=>!e.Deleted&&File.Exists(Blob(e.Offer.Id))&&(!e.Outgoing||e.Confirmed)).ToArray();
            var now=DateTime.UtcNow;
            foreach(var e in candidates){
                var path=SavedPath(e.Offer.Id);
                if(path==null||!string.Equals(Path.GetDirectoryName(path),folder,StringComparison.OrdinalIgnoreCase)||File.Exists(path)){missingSince.Remove(e.Offer.Id);continue;}
                // A renamed/moved copy in this folder must not be treated as deletion.
                if(!Directory.Exists(folder)){missingSince.Clear();return;}
                if(!missingSince.TryGetValue(e.Offer.Id,out var first)){missingSince[e.Offer.Id]=now;continue;}
                if(now-first<TimeSpan.FromSeconds(12))continue;
                // Verify directory access, and avoid interpreting a rename as a delete.
                bool found=false;
                foreach(var candidate in Directory.EnumerateFiles(folder).Take(5001)){
                    var info=new FileInfo(candidate);
                    if((info.Attributes&FileAttributes.ReparsePoint)==0&&info.Length==e.Offer.Size&&Hash(candidate)==e.Offer.Hash){found=true;break;}
                }
                if(found){missingSince.Remove(e.Offer.Id);continue;}
                Save(e with{Deleted=true,DeleteAck=false});missingSince.Remove(e.Offer.Id);
            }
        }
    }
    public FileReply Handle(FileRequest r,int maxChunk=Chunk){lock(gate){try{
        if(r.Op=="renames"){var aliases=Entries().Where(e=>!e.Deleted&&e.DisplayName!=null).OrderBy(e=>e.Offer.Id,StringComparer.Ordinal).ToArray();int skip=(int)Math.Clamp(r.Offset,0,aliases.Length);var page=aliases.Skip(skip).Take(40).Select(e=>e.Offer with{Name=e.DisplayName!}).ToArray();return new(Offset:skip+page.Length<aliases.Length?skip+page.Length:0,Files:page);}
        if(r.Op=="list")return new(Files:Entries().Where(e=>!e.Deleted&&e.Outgoing&&!e.Confirmed).Take(50).Select(e=>e.Offer).ToArray());
        if(r.Op=="deletions")return new(Files:Entries().Where(e=>e.Deleted&&!e.DeleteAck).OrderBy(e=>e.Offer.Id,StringComparer.Ordinal).Take(40).Select(e=>e.Offer).ToArray());
        if(!ValidId(r.Id))throw new InvalidDataException("Invalid file ID");
        var id=r.Id!;var e=Entry(id);
        if(r.Op=="deleteAck"){
            if(e==null||!e.Deleted||r.Offer==null||r.Offer.Hash!=e.Offer.Hash||r.Offer.Size!=e.Offer.Size||r.Offer.Id!=id)throw new InvalidDataException("Deletion acknowledgement mismatch");
            Save(e with{DeleteAck=true});return new();
        }
        if(e?.Deleted==true)throw new InvalidDataException("File was deleted on Windows");
        switch(r.Op){
            case "put":
                if(!Valid(r.Offer)||r.Offer!.Id!=id||r.Data==null||r.Data.Length>maxChunk||r.Offset<0)throw new InvalidDataException("Invalid upload");
                if(e==null){if(Entries().Count(x=>!x.Deleted&&!x.Outgoing&&!File.Exists(Blob(x.Offer.Id)))>=50)throw new InvalidDataException("Incoming queue full");e=new FileEntry(r.Offer,false);Save(e);}
                if(e.Outgoing||e.Offer!=r.Offer)throw new InvalidDataException("File metadata mismatch");
                if(File.Exists(Blob(id)))return new(Offset:e.Offer.Size);
                long pos=Length(Part(id));if(pos!=r.Offset)return new(Offset:pos);
                if(pos>e.Offer.Size||r.Data.Length>e.Offer.Size-pos)throw new InvalidDataException("File length exceeded");
                using(var f=new FileStream(Part(id),FileMode.Append,FileAccess.Write)){f.Write(r.Data);f.Flush(true);}
                pos+=r.Data.Length;
                if(pos==e.Offer.Size){if(Hash(Part(id))!=e.Offer.Hash){File.Delete(Part(id));throw new InvalidDataException("Checksum mismatch; retry");}File.Move(Part(id),Blob(id),true);}
                return new(Offset:pos);
            case "get":
                if(e==null||!e.Outgoing||!File.Exists(Blob(id))||r.Offset<0||r.Offset>e.Offer.Size)throw new InvalidDataException("File unavailable");
                using(var f=File.OpenRead(Blob(id))){f.Position=r.Offset;var bytes=new byte[(int)Math.Min(Math.Clamp(r.Limit,1,maxChunk),e.Offer.Size-r.Offset)];f.ReadExactly(bytes);return new(Offset:r.Offset+bytes.Length,Data:bytes);}
            case "ack":
                if(e==null||!e.Outgoing)throw new InvalidDataException("File unavailable");
                Save(e with {Confirmed=true});return new(Offset:e.Offer.Size);
            default:throw new InvalidDataException("Unknown file operation");
        }
    }catch(Exception ex){return new(Error:ex is IOException?"File operation failed":ex.Message);}}}
    public byte[] Exchange(byte[] payload,LinkStore notes,int maxChunk=Chunk){
        using var doc=JsonDocument.Parse(payload);
        if(doc.RootElement.TryGetProperty("op",out _)){var req=JsonSerializer.Deserialize<FileRequest>(payload,LinkStore.Json)??throw new InvalidDataException("Invalid file request");return JsonSerializer.SerializeToUtf8Bytes(Handle(req,maxChunk),LinkStore.Json);}
        var envelope=JsonSerializer.Deserialize<Envelope>(payload,LinkStore.Json)??throw new InvalidDataException("Invalid notes");
        return JsonSerializer.SerializeToUtf8Bytes(new Envelope(notes.Merge(envelope.Items)),LinkStore.Json);
    }
}
