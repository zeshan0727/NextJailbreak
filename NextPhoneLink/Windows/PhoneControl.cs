using System.Buffers.Binary;
using System.IO;
using System.Text.Json;
namespace NextPhoneLink;
// Explicitly authorized test session over the existing Apple USB transport.
// No network listener. Go-iOS captures are transferred through an anonymous pipe.
internal sealed class PhoneControl:IDisposable{
    private readonly string udid,code;
    private Stream? stream;
    private readonly GoIosCapture capture;
    private readonly SemaphoreSlim commandGate=new(1,1);
    internal sealed class Rejected(string message):IOException(message){}
    public bool TouchVerified{get;private set;}
    public int TestHits{get;private set;}
    public bool ReportsTouchVerification{get;private set;}
    public double Width{get;private set;}
    public double Height{get;private set;}
    public bool AppOpened{get;private set;}
    public bool InputAvailable{get;private set;}=true;
    public bool Paired{get;private set;}
    public int LaunchState{get;private set;}
    public PhoneControl(string udid,string code){this.udid=udid;this.code=code;capture=new GoIosCapture(udid);}
    private async Task<JsonElement> Call(object body,CancellationToken ct){
        await commandGate.WaitAsync(ct);
        try{return await CallCore(body,ct);}
        catch(Rejected){throw;}
        catch{stream?.Dispose();stream=null;throw;}
        finally{commandGate.Release();}
    }
    private async Task<JsonElement> CallCore(object body,CancellationToken ct){
        var socket=stream??throw new IOException("No active USB control session.");
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(TimeSpan.FromSeconds(7));
        byte[] payload=JsonSerializer.SerializeToUtf8Bytes(body);
        if(payload.Length>65536)throw new InvalidDataException("Request too large.");
        byte[] header=new byte[4];BinaryPrimitives.WriteInt32BigEndian(header,payload.Length);
        try{
        await socket.WriteAsync(header,timeout.Token);await socket.WriteAsync(payload,timeout.Token);
        await socket.ReadExactlyAsync(header,timeout.Token);
        int n=BinaryPrimitives.ReadInt32BigEndian(header);
        if(n<1||n>8*1024*1024)throw new IOException("Invalid response size.");
        byte[] reply=new byte[n];await socket.ReadExactlyAsync(reply,timeout.Token);
        using var doc=JsonDocument.Parse(reply);
        var root=doc.RootElement;
        if(!root.TryGetProperty("ok",out var ok)||ok.ValueKind!=JsonValueKind.True)throw new Rejected(root.TryGetProperty("error",out var e)?e.GetString()??"Request rejected":"Request rejected");
        return root.Clone();
        }catch(OperationCanceledException)when(!ct.IsCancellationRequested){throw new IOException("Control request timed out: "+(body.GetType().GetProperty("op")?.GetValue(body)?.ToString()??"unknown")+". Reconnect with the phone unlocked.");}
    }
    public Task PrepareCapture(CancellationToken ct)=>capture.Prepare(ct);
    public async Task Start(string bundle,CancellationToken ct){
        if(bundle.Length==0||bundle.Length>255||bundle.Any(c=>!char.IsAsciiLetterOrDigit(c)&&c!='.'&&c!='-'))throw new InvalidDataException("Invalid app bundle ID.");
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(TimeSpan.FromSeconds(8));
        try{stream=await UsbLink.OpenDeviceStream(udid,9100,timeout.Token);}catch(OperationCanceledException)when(!ct.IsCancellationRequested){throw new IOException("USB connection timed out.");}
        var root=await Call(new{op="hello",code},timeout.Token);
        if(!root.TryGetProperty("protocol",out var protocol)||protocol.GetInt32()!=3)throw new IOException("Install Next Phone Control 0.1.2 before connecting.");
        Width=root.GetProperty("width").GetDouble();Height=root.GetProperty("height").GetDouble();
        if(Width<=0||Height<=0)throw new IOException("Invalid initial screen geometry.");
        Paired=true;
    }
    public async Task Launch(string bundle,CancellationToken ct){await Call(new{op="launch",bundle},ct);}
    public async Task Ping(CancellationToken ct){
        var reply=await Call(new{op="ping"},ct);
        LaunchState=reply.GetProperty("launchState").GetInt32();AppOpened=LaunchState==2;
        ReportsTouchVerification=reply.TryGetProperty("touchVerified",out var v);
        TouchVerified=ReportsTouchVerification&&v.ValueKind==JsonValueKind.True;
        TestHits=reply.TryGetProperty("testHits",out var hits)&&hits.TryGetInt32(out var count)?count:0;
    }
    public async Task<byte[]> Screenshot(CancellationToken ct){
        await Ping(ct);
        var bytes=await capture.Capture(ct);
        // Never display a frame after authorization has expired or been revoked.
        await Ping(ct);
        return bytes;
    }
    // Retry only a confirmed rejection before execution, never ambiguous timeouts.
    private async Task InputCommand(object command,CancellationToken ct){
        var deadline=System.Diagnostics.Stopwatch.StartNew();
        while(true){
            try{await Call(command,ct);return;}
            catch(Rejected ex) when(ex.Message=="Input busy."&&deadline.ElapsedMilliseconds<500){
                await Task.Delay(45,ct);
            }
        }
    }
    public async Task Gesture(double x,double y,double x2,double y2,int duration,CancellationToken ct){
        if(!InputAvailable)throw new IOException("iOS HID input API is unavailable.");
        int ms=Math.Clamp(duration,60,1000);
        await InputCommand(new{op="gesture",x,y,x2,y2,ms},ct);
        await Task.Delay(ms+25,ct);
    }
    public async Task Type(string text,CancellationToken ct){
        if(string.IsNullOrEmpty(text))return;
        if(text.Length>64)throw new IOException("Use up to 64 ASCII characters per entry.");
        if(!InputAvailable)throw new IOException("iOS keyboard API is unavailable.");
        await InputCommand(new{op="type",text},ct);
        await Task.Delay(Math.Max(50,text.Length*50+15),ct);
    }
    public async Task Home(CancellationToken ct){await Call(new{op="home"},ct);}
    public async Task End(){
        try{if(stream!=null){using var ct=new CancellationTokenSource(TimeSpan.FromSeconds(2));await Call(new{op="stop"},ct.Token);}}catch{}
        finally{Dispose();}
    }
    public void Dispose(){capture.Dispose();stream?.Dispose();stream=null;}
}
