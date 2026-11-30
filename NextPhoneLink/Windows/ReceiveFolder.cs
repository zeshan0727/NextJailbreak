using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
namespace NextPhoneLink;
public sealed class ReceiveFolder
{
    private readonly string settingsPath;
    private readonly object gate = new();
    private string? folder;
    public string? Folder { get { lock(gate) return folder; } }
    public string? SettingsError { get; private set; }
    public ReceiveFolder(string settingsPath)
    {
        this.settingsPath=settingsPath;
        try {
            if(File.Exists(settingsPath)){
                var value=JsonSerializer.Deserialize<string>(File.ReadAllText(settingsPath));
                if(!string.IsNullOrWhiteSpace(value)&&Path.IsPathFullyQualified(value))folder=Path.GetFullPath(value);
            }
        } catch(Exception ex){SettingsError="Could not load receive folder: "+ex.Message;}
    }
    public void Set(string path)
    {
        var full=Path.GetFullPath(path);
        if(!Directory.Exists(full))throw new DirectoryNotFoundException("Choose an existing folder.");
        var probe=Path.Combine(full,".nextphonelink-"+Guid.NewGuid().ToString("N")+".tmp");
        try {using(var stream=new FileStream(probe,FileMode.CreateNew,FileAccess.Write,FileShare.None,4096,FileOptions.DeleteOnClose)){stream.WriteByte(0);}}
        catch(Exception ex){throw new IOException("Cannot write to selected folder: "+ex.Message,ex);}
        lock(gate){
            File.WriteAllText(settingsPath+".tmp",JsonSerializer.Serialize(full));
            File.Move(settingsPath+".tmp",settingsPath,true);
            folder=full;SettingsError=null;
        }
    }
    public static string SafeName(string input)
    {
        var name=Path.GetFileName(input).TrimEnd(' ','.');
        if(string.IsNullOrWhiteSpace(name))name="Received file";
        var stem=name.Split('.')[0].TrimEnd(' ').ToUpperInvariant();
        string[] reserved={"CON","PRN","AUX","NUL","COM1","COM2","COM3","COM4","COM5","COM6","COM7","COM8","COM9","LPT1","LPT2","LPT3","LPT4","LPT5","LPT6","LPT7","LPT8","LPT9","COM¹","COM²","COM³","LPT¹","LPT²","LPT³"};
        if(reserved.Contains(stem))name="_"+name;
        return name;
    }
    public static string SaveVerified(string source,string folder,FileOffer offer)
    {
        if(!Directory.Exists(folder))throw new DirectoryNotFoundException("Receive folder unavailable. Choose a valid folder in Settings.");
        var name=SafeName(offer.Name);
        var stem=Path.GetFileNameWithoutExtension(name);
        var ext=Path.GetExtension(name);
        var temp=Path.Combine(folder,".nextphonelink-"+offer.Id+"-"+Guid.NewGuid().ToString("N")+".tmp");
        try{
            using(var input=File.OpenRead(source))
            using(var output=new FileStream(temp,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
                input.CopyTo(output);output.Flush(true);
            }
            using(var check=File.OpenRead(temp)){
                if(check.Length!=offer.Size || !Convert.ToHexString(SHA256.HashData(check)).Equals(offer.Hash,StringComparison.OrdinalIgnoreCase))
                    throw new InvalidDataException("Received file failed verification.");
            }
            for(int i=0;i<10000;i++){
                var target=Path.Combine(folder,i==0?name:$"{stem} ({i}){ext}");
                try {File.Move(temp,target,false);return target;}
                catch(IOException) when(File.Exists(target)||Directory.Exists(target)){}
            }
            throw new IOException("Too many duplicate file names.");
        } finally {try{File.Delete(temp);}catch{}}
    }
}
