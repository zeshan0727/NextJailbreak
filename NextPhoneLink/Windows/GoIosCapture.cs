using System.Diagnostics;
using System.IO;
using System.Text.Json;

namespace NextPhoneLink;

// Reuse the user-installed Go-iOS tool in Documents, independently of app updates.
// Always scope the command to the selected USB device; do not download or sign anything.
internal sealed class GoIosCapture : IDisposable
{
    private readonly string udid;
    private readonly string folder;
    private readonly string exe;
    private Process? helper;
    private Task<string>? helperErrors;
    public GoIosCapture(string udid)
    {
        if(udid.Length<20||udid.Length>64||udid.Any(c=>!Uri.IsHexDigit(c)&&c!='-'))
            throw new InvalidDataException("Invalid USB device identifier.");
        this.udid=udid;
        folder=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),"NextPhoneTools");
        exe=Path.Combine(folder,"ios.exe");
    }

    private async Task<string> Run(string[] args,TimeSpan limit,CancellationToken ct)
    {
        if(!File.Exists(exe))throw new FileNotFoundException("Go-iOS not found. Place ios.exe in Documents\\NextPhoneTools.");
        using var process=new Process{StartInfo=new ProcessStartInfo{
            FileName=exe,WorkingDirectory=folder,UseShellExecute=false,CreateNoWindow=true,
            RedirectStandardOutput=true,RedirectStandardError=true,
            StandardOutputEncoding=System.Text.Encoding.UTF8,StandardErrorEncoding=System.Text.Encoding.UTF8
        }};
        foreach(var arg in args)process.StartInfo.ArgumentList.Add(arg);
        process.StartInfo.ArgumentList.Add("--udid="+udid);
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeout.CancelAfter(limit);
        process.Start();
        var stdout=process.StandardOutput.ReadToEndAsync();
        var stderr=process.StandardError.ReadToEndAsync();
        try {
            await process.WaitForExitAsync(timeout.Token);
            var result=await stdout.WaitAsync(timeout.Token)+"\n"+await stderr.WaitAsync(timeout.Token);
            string? error=null;
            foreach(var line in result.Split('\n')){
                try{
                    using var doc=JsonDocument.Parse(line);
                    var entry=doc.RootElement;
                    if(entry.TryGetProperty("level",out var level)&&level.GetString()=="ERROR"){
                        error=entry.TryGetProperty("err",out var detail)?detail.ToString():entry.TryGetProperty("msg",out var message)?message.ToString():"Go-iOS reported an error.";
                    }
                }catch(JsonException){}
            }
            if(process.ExitCode!=0||error!=null)throw new IOException("Go-iOS: "+(error??"exit code "+process.ExitCode));
            return result;
        }catch(OperationCanceledException)when(!ct.IsCancellationRequested){
            throw new IOException("Go-iOS "+args[0]+" timed out.");
        }finally{
            try{if(!process.HasExited){process.Kill(true);await process.WaitForExitAsync().WaitAsync(TimeSpan.FromSeconds(2));}}catch{}
        }
    }

    private static bool HasMessage(string logs,string value)
    {
        foreach(var line in logs.Split('\n')){
            try{
                using var doc=JsonDocument.Parse(line);
                if(doc.RootElement.TryGetProperty("msg",out var msg)&&msg.GetString()==value)return true;
            }catch(JsonException){}
        }
        return false;
    }

    // The iOS 16.0 image is the one previously installed by the device owner.
    // Verify the current selected device's firmware before mounting it.
    public async Task Prepare(CancellationToken ct)
    {
        var logs=await Run(new[]{"image","list"},TimeSpan.FromSeconds(8),ct);
        if(HasMessage(logs,"image signature"))return;
        if(!HasMessage(logs,"none"))throw new IOException("Could not verify the developer image. Run ios.exe image list.");
        var info=await Run(new[]{"info"},TimeSpan.FromSeconds(8),ct);
        bool ios16=false;
        foreach(var line in info.Split('\n')){
            try{
                using var doc=JsonDocument.Parse(line);
                var root=doc.RootElement;
                if(root.TryGetProperty("ProductVersion",out var version)&&version.GetString()=="16.0")ios16=true;
            }catch(JsonException){}
        }
        // Some CLI builds pretty-print the lockdown response.
        if(!ios16){
            int begin=info.IndexOf('{'),end=info.LastIndexOf('}');
            if(begin>=0&&end>begin){
                try{using var doc=JsonDocument.Parse(info[begin..(end+1)]);ios16=doc.RootElement.TryGetProperty("ProductVersion",out var v)&&v.GetString()=="16.0";}catch(JsonException){}
            }
        }
        if(!ios16)throw new IOException("Developer image missing. Automatic mounting requires confirmation of iOS 16.0; use Go-iOS image mount manually.");
        string image=Path.Combine(folder,"devimages","16.0","DeveloperDiskImage.dmg");
        if(!File.Exists(image)||!File.Exists(image+".signature"))throw new IOException("Missing iOS 16.0 DeveloperDiskImage.dmg or its signature in Documents\\NextPhoneTools\\devimages\\16.0.");
        await Run(new[]{"image","mount","--path="+image},TimeSpan.FromSeconds(30),ct);
        if(!HasMessage(await Run(new[]{"image","list"},TimeSpan.FromSeconds(8),ct),"image signature"))
            throw new IOException("Developer image could not be verified after mounting.");
    }

    public async Task<byte[]> Capture(CancellationToken ct)
    {
        if(helper==null){
            string path=Path.Combine(AppContext.BaseDirectory,"Capture","NextPhoneCapture.exe");
            if(!File.Exists(path))throw new IOException("Capture helper missing. Extract the complete Windows ZIP.");
            helper=new Process{StartInfo=new ProcessStartInfo{FileName=path,WorkingDirectory=Path.GetDirectoryName(path)!,UseShellExecute=false,CreateNoWindow=true,RedirectStandardInput=true,RedirectStandardOutput=true,RedirectStandardError=true}};
            helper.StartInfo.ArgumentList.Add(udid);
            helper.Start();
            helperErrors=helper.StandardError.ReadToEndAsync();
        }
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(TimeSpan.FromSeconds(12));
        try{
            var input=helper.StandardInput.BaseStream;
            await input.WriteAsync(new byte[]{1},timeout.Token);
            await input.FlushAsync(timeout.Token);
            byte[] header=new byte[4];
            var output=helper.StandardOutput.BaseStream;
            await output.ReadExactlyAsync(header,timeout.Token);
            int length=System.Buffers.Binary.BinaryPrimitives.ReadInt32BigEndian(header);
            if(length<=0||length>32*1024*1024)throw new IOException("Invalid capture response size.");
            byte[] frame=new byte[length];
            await output.ReadExactlyAsync(frame,timeout.Token);
            return frame;
        }catch(Exception ex){
            string detail=helperErrors?.IsCompletedSuccessfully==true?helperErrors.Result.Trim():"";
            Dispose();
            if(ct.IsCancellationRequested)throw;
            throw new IOException("Persistent USB capture failed: "+(detail.Length>0?detail:ex.Message),ex);
        }
    }
    public void Dispose(){
        var process=helper;helper=null;helperErrors=null;
        if(process==null)return;
        try{if(!process.HasExited)process.Kill(true);}catch{}
        process.Dispose();
    }
}
