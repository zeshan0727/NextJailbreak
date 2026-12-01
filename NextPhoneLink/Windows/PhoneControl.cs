using System.Buffers.Binary;
using System.IO;
using System.Text.Json;
namespace NextPhoneLink;
// Explicitly authorized test session over the existing Apple USB transport.
// No network listener, no saved pairing code, no screenshot files.
internal sealed class PhoneControl:IDisposable{
    private readonly string udid,code;
    private Stream? stream;
    public double Width{get;private set;}
    public double Height{get;private set;}
    public bool AppOpened{get;private set;}
    public bool InputAvailable{get;private set;}
    public PhoneControl(string udid,string code){this.udid=udid;this.code=code;}
    private async Task<JsonElement> Call(object body,CancellationToken ct){
        var socket=stream??throw new IOException("No active USB control session.");
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(TimeSpan.FromSeconds(5));
        byte[] payload=JsonSerializer.SerializeToUtf8Bytes(body);
        if(payload.Length>65536)throw new InvalidDataException("Request too large.");
        byte[] header=new byte[4];BinaryPrimitives.WriteInt32BigEndian(header,payload.Length);
        await socket.WriteAsync(header,timeout.Token);await socket.WriteAsync(payload,timeout.Token);
        await socket.ReadExactlyAsync(header,timeout.Token);
        int n=BinaryPrimitives.ReadInt32BigEndian(header);
        if(n<1||n>8*1024*1024)throw new IOException("Invalid response size.");
        byte[] reply=new byte[n];await socket.ReadExactlyAsync(reply,timeout.Token);
        using var doc=JsonDocument.Parse(reply);
        var root=doc.RootElement;
        if(!root.TryGetProperty("ok",out var ok)||ok.ValueKind!=JsonValueKind.True)throw new IOException(root.TryGetProperty("error",out var e)?e.GetString()??"Request rejected":"Request rejected");
        return root.Clone();
    }
    public async Task Start(string bundle,CancellationToken ct){
        if(bundle.Length==0||bundle.Length>255||bundle.Any(c=>!char.IsAsciiLetterOrDigit(c)&&c!='.'&&c!='-'))throw new InvalidDataException("Invalid app bundle ID.");
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(TimeSpan.FromSeconds(8));
        stream=await UsbLink.OpenDeviceStream(udid,9100,timeout.Token);
        var root=await Call(new{op="hello",code,bundle},timeout.Token);
        AppOpened=root.TryGetProperty("opened",out var opened)&&opened.GetBoolean();
        InputAvailable=root.TryGetProperty("inputAPI",out var input)&&input.GetBoolean();
        await RefreshSize(ct);
    }
    public async Task RefreshSize(CancellationToken ct){
        var result=await Call(new{op="size"},ct);
        Width=result.GetProperty("width").GetDouble();Height=result.GetProperty("height").GetDouble();
        if(Width<=0||Height<=0)throw new IOException("Invalid device screen size.");
    }
    public async Task<byte[]> Screenshot(CancellationToken ct){
        var root=await Call(new{op="frame"},ct);
        return Convert.FromBase64String(root.GetProperty("image").GetString()??throw new IOException("No screen image."));
    }
    public async Task Gesture(double x,double y,double x2,double y2,int duration,CancellationToken ct){
        if(!InputAvailable)throw new IOException("iOS HID input API is unavailable.");
        await Call(new{op="gesture",x,y,x2,y2,ms=Math.Clamp(duration,60,1000)},ct);
    }
    public async Task Type(string text,CancellationToken ct){
        if(string.IsNullOrEmpty(text))return;
        if(text.Length>64)throw new IOException("Use up to 64 ASCII characters per entry.");
        if(!InputAvailable)throw new IOException("iOS keyboard API is unavailable.");
        await Call(new{op="type",text},ct);
    }
    public async Task Home(CancellationToken ct){await Call(new{op="home"},ct);}
    public async Task End(){
        if(stream==null)return;
        try{using var ct=new CancellationTokenSource(TimeSpan.FromSeconds(2));await Call(new{op="stop"},ct.Token);}catch{}
        finally{stream.Dispose();stream=null;}
    }
    public void Dispose(){stream?.Dispose();stream=null;}
}
