using System.Diagnostics;
using System.IO;
using System.Xml;
using System.Xml.Linq;
namespace NextPhoneLink;
public static class UsbAppInventory {
    public static PhoneApp[] Parse(string xml){
        var settings=new XmlReaderSettings{DtdProcessing=DtdProcessing.Ignore,XmlResolver=null,MaxCharactersInDocument=96*1024*1024};
        using var reader=XmlReader.Create(new StringReader(xml),settings);
        var doc=XDocument.Load(reader);
        return doc.Descendants("dict").Select(d=>{
            var children=d.Elements().ToArray();var map=new Dictionary<string,string>();
            for(int i=0;i+1<children.Length;i+=2)if(children[i].Name=="key"&&(children[i+1].Name=="string"||children[i+1].Name=="data"))map[children[i].Value]=children[i+1].Value;
            var id=map.GetValueOrDefault("CFBundleIdentifier","");
            return new PhoneApp(id,map.GetValueOrDefault("CFBundleDisplayName",map.GetValueOrDefault("CFBundleName",id)).TrimStart('\uFEFF','\u200E','\u200F'),map.GetValueOrDefault("CFBundleShortVersionString",map.GetValueOrDefault("CFBundleVersion","")),"USB inventory",map.GetValueOrDefault("ApplicationType",""),map.GetValueOrDefault("NPLIconPNG"));
        }).Where(x=>x.AppId.Length>0).DistinctBy(x=>x.AppId).OrderBy(x=>x.Name).ToArray();
    }
    public static async Task<string?> LoadIcon(string executable,string udid,string appId,CancellationToken ct){
        if(!File.Exists(executable)||!AppIconCache.ValidId(appId))return null;
        if(udid.Length<20||udid.Length>64||udid.Any(c=>!Uri.IsHexDigit(c)&&c!='-'))throw new InvalidDataException("Invalid USB device.");
        using var process=new Process{StartInfo=new ProcessStartInfo{FileName=executable,WorkingDirectory=Path.GetDirectoryName(executable)!,UseShellExecute=false,RedirectStandardOutput=true,RedirectStandardError=true,CreateNoWindow=true}};
        process.StartInfo.ArgumentList.Add("--icon");process.StartInfo.ArgumentList.Add(udid);process.StartInfo.ArgumentList.Add(appId);
        process.Start();using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(TimeSpan.FromSeconds(15));
        var error=process.StandardError.ReadToEndAsync(timeout.Token);
        try{
            using var data=new MemoryStream();var buffer=new byte[8192];var stream=process.StandardOutput.BaseStream;
            int n;while((n=await stream.ReadAsync(buffer.AsMemory(),timeout.Token))>0){if(data.Length+n>AppIconCache.MaxIconBytes)throw new InvalidDataException("App icon too large.");data.Write(buffer,0,n);}
            await process.WaitForExitAsync(timeout.Token);await error;
            if(process.ExitCode!=0)return null;
            var encoded=Convert.ToBase64String(data.ToArray());return AppIconCache.IconBytes(encoded)!=null?encoded:null;
        }catch{try{process.Kill(true);}catch{}throw;}
    }
    public static async Task<PhoneApp[]> Load(string executable,string udid,CancellationToken ct){
        if(!Path.IsPathFullyQualified(executable)||!File.Exists(executable))throw new FileNotFoundException("The bundled USB inventory helper is missing. Extract the entire Windows ZIP, including the Inventory folder.");
        if(udid.Length<20||udid.Length>64||udid.Any(c=>!Uri.IsHexDigit(c)&&c!='-'))throw new InvalidDataException("Enter the USB device UDID to select the correct iPhone.");
        using var process=new Process{StartInfo=new ProcessStartInfo{FileName=executable,UseShellExecute=false,RedirectStandardOutput=true,RedirectStandardError=true,StandardOutputEncoding=System.Text.Encoding.UTF8,StandardErrorEncoding=System.Text.Encoding.UTF8,CreateNoWindow=true}};
        process.StartInfo.ArgumentList.Add(udid);
        process.StartInfo.WorkingDirectory=Path.GetDirectoryName(executable)!;
        process.Start();var output=process.StandardOutput.ReadToEndAsync(ct);var error=process.StandardError.ReadToEndAsync(ct);
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(TimeSpan.FromSeconds(180));
        try{await process.WaitForExitAsync(timeout.Token);}catch{try{process.Kill(true);}catch{}throw;}
        var result=await output;var details=await error;
        if(process.ExitCode!=0)throw new IOException("Inventory failed. Verify USB trust and unlock your iPhone. "+details[..Math.Min(details.Length,250)]);
        var start=result.IndexOf("<?xml",StringComparison.Ordinal);if(start>=0)result=result[start..];return Parse(result);
    }
}
