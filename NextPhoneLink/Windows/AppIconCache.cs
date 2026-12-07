using System.IO;
using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
namespace NextPhoneLink;
public sealed class AppIconCache {
    public const int MaxIconBytes=524288;
    private const long MaxCacheBytes=96L*1024*1024;
    private readonly string path;
    public AppIconCache(string path){this.path=path;}
    public static string ScopeKey(string usb,string bluetooth)=>Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(usb.ToUpperInvariant()+"\n"+bluetooth))).ToLowerInvariant();
    public static bool ValidId(string? id)=>id!=null&&id.Length>0&&id.Length<=255&&id.All(c=>char.IsAsciiLetterOrDigit(c)||c=='.'||c=='-'||c=='_')&&id.Any(char.IsAsciiLetterOrDigit);
    public static byte[]? IconBytes(string? encoded){
        if(string.IsNullOrWhiteSpace(encoded)||encoded.Length>MaxIconBytes*2)return null;
        try{
            var b=Convert.FromBase64String(encoded);
            if(b.Length<33||b.Length>MaxIconBytes||!b.AsSpan(0,8).SequenceEqual(new byte[]{137,80,78,71,13,10,26,10})||!b.AsSpan(12,4).SequenceEqual("IHDR"u8))return null;
            var w=BinaryPrimitives.ReadUInt32BigEndian(b.AsSpan(16,4));var h=BinaryPrimitives.ReadUInt32BigEndian(b.AsSpan(20,4));
            return w is >0 and <=2048 && h is >0 and <=2048?b:null;
        }catch(FormatException){return null;}
    }
    public PhoneApp[] Load(){
        if(!File.Exists(path))return Array.Empty<PhoneApp>();
        if(new FileInfo(path).Length>MaxCacheBytes)throw new InvalidDataException("Icon cache too large.");
        using var input=File.OpenRead(path);
        return Clean(JsonSerializer.Deserialize<PhoneApp[]>(input)??Array.Empty<PhoneApp>());
    }
    public void Save(PhoneApp[] apps){
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var tmp=path+".tmp";
        try{
            using(var f=new FileStream(tmp,FileMode.Create,FileAccess.Write,FileShare.None)){JsonSerializer.Serialize(f,Clean(apps));f.Flush(true);}
            if(new FileInfo(tmp).Length>MaxCacheBytes)throw new InvalidDataException("Icon cache too large.");
            File.Move(tmp,path,true);
        }finally{try{File.Delete(tmp);}catch{}}
    }
    private static PhoneApp[] Clean(IEnumerable<PhoneApp> apps)=>apps.Where(a=>a!=null&&ValidId(a.AppId)).DistinctBy(a=>a.AppId,StringComparer.OrdinalIgnoreCase).Take(2500).Select(a=>a with{IconBase64=IconBytes(a.IconBase64)==null?null:a.IconBase64}).ToArray();
    public static PhoneApp[] Merge(PhoneApp[] existing,PhoneApp[] fresh,bool full){
        var previous=Clean(existing).ToDictionary(a=>a.AppId,StringComparer.OrdinalIgnoreCase);
        var result=full?new Dictionary<string,PhoneApp>(StringComparer.OrdinalIgnoreCase):new Dictionary<string,PhoneApp>(previous,StringComparer.OrdinalIgnoreCase);
        foreach(var app in Clean(fresh)){
            previous.TryGetValue(app.AppId,out var old);
            if(old!=null&&app.Source=="Notification discovered"){
                result[app.AppId]=old with{IconBase64=app.IconBase64??old.IconBase64};continue;
            }
            var keep=old!=null&&(string.IsNullOrEmpty(app.Version)||string.IsNullOrEmpty(old.Version)||app.Version==old.Version);
            result[app.AppId]=app with{IconBase64=app.IconBase64??(keep?old?.IconBase64:null)};
        }
        // Some system/jailbreak apps are only discoverable via ANCS; retain their targeted icons.
        if(full)foreach(var app in previous.Values.Where(a=>a.Source=="Notification discovered"&&!result.ContainsKey(a.AppId)))result[app.AppId]=app;
        return Clean(result.Values).OrderBy(a=>a.Name,StringComparer.OrdinalIgnoreCase).ToArray();
    }
}
