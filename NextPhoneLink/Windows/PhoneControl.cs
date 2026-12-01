using System.IO;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json;
namespace NextPhoneLink;
// Explicitly authorized, USB-only client of an already running developer XCTest agent.
internal sealed class PhoneControl:IDisposable{
    private readonly HttpClient client;
    private string? session;
    public double Width{get;private set;}
    public double Height{get;private set;}
    public PhoneControl(string udid){
        client=new HttpClient(new SocketsHttpHandler{UseProxy=false,AllowAutoRedirect=false,ConnectCallback=async(_,ct)=>await UsbLink.OpenDeviceStream(udid,8100,ct)}){BaseAddress=new Uri("http://localhost:8100"),Timeout=TimeSpan.FromSeconds(25),MaxResponseContentBufferSize=16*1024*1024};
    }
    private async Task<JsonElement> Call(string path,object? body,CancellationToken ct){
        using var request=new HttpRequestMessage(body==null?HttpMethod.Get:HttpMethod.Post,path);
        if(body!=null)request.Content=new StringContent(JsonSerializer.Serialize(body),Encoding.UTF8,"application/json");
        using var response=await client.SendAsync(request,ct);
        using var doc=JsonDocument.Parse(await response.Content.ReadAsStringAsync(ct));
        var root=doc.RootElement;
        if(!response.IsSuccessStatusCode||root.TryGetProperty("value",out var error)&&error.ValueKind==JsonValueKind.Object&&error.TryGetProperty("error",out _)){
            string message=root.TryGetProperty("value",out var v)&&v.ValueKind==JsonValueKind.Object&&v.TryGetProperty("message",out var m)?m.GetString()??"Request rejected":"Request rejected";
            throw new IOException("iPhone control: "+message[..Math.Min(message.Length,300)]);
        }
        return root.Clone();
    }
    private string Route(string path)=>"/session/"+Uri.EscapeDataString(session??throw new InvalidOperationException("No control session"))+path;
    public async Task Start(string bundle,CancellationToken ct){
        if(bundle.Length==0||bundle.Length>255||bundle.Any(c=>!char.IsAsciiLetterOrDigit(c)&&c!='.'&&c!='-'))throw new InvalidDataException("Invalid app bundle ID.");
        await Call("/status",null,ct);
        var root=await Call("/session",new{capabilities=new{alwaysMatch=new{bundleId=bundle,shouldWaitForQuiescence=false,shouldUseTestManagerForVisibilityDetection=false}}},ct);
        var value=root.GetProperty("value");
        session=value.TryGetProperty("sessionId",out var id)?id.GetString():root.TryGetProperty("sessionId",out id)?id.GetString():null;
        if(string.IsNullOrEmpty(session))throw new IOException("The test agent did not return a session ID.");
        await RefreshSize(ct);
    }
    public async Task RefreshSize(CancellationToken ct){
        var result=(await Call(Route("/window/size"),null,ct)).GetProperty("value");
        Width=result.GetProperty("width").GetDouble();Height=result.GetProperty("height").GetDouble();
        if(Width<=0||Height<=0)throw new IOException("Invalid device screen size.");
    }
    public async Task<byte[]> Screenshot(CancellationToken ct){
        var root=await Call(Route("/screenshot"),null,ct);
        return Convert.FromBase64String(root.GetProperty("value").GetString()??throw new IOException("No screen image."));
    }
    public async Task Gesture(double x,double y,double x2,double y2,int duration,CancellationToken ct){
        int X(double v)=>(int)Math.Clamp(v*Width,0,Math.Max(0,Width-1));
        int Y(double v)=>(int)Math.Clamp(v*Height,0,Math.Max(0,Height-1));
        var actions=new object[]{new{type="pointerMove",duration=0,x=X(x),y=Y(y),origin="viewport"},new{type="pointerDown",button=0},new{type="pointerMove",duration=Math.Clamp(duration,60,1500),x=X(x2),y=Y(y2),origin="viewport"},new{type="pointerUp",button=0}};
        await Call(Route("/actions"),new{actions=new[]{new{type="pointer",id="finger",parameters=new{pointerType="touch"},actions}}},ct);
    }
    public async Task Type(string text,CancellationToken ct){
        if(string.IsNullOrEmpty(text)||text.Length>4096)return;
        await Call(Route("/wda/keys"),new{value=new[]{text}},ct);
    }
    public async Task Home(CancellationToken ct){await Call("/wda/homescreen",new{},ct);}
    public async Task End(){
        if(session==null)return;string path=Route("");session=null;
        try{using var ct=new CancellationTokenSource(TimeSpan.FromSeconds(3));using var response=await client.DeleteAsync(path,ct.Token);}catch{}
    }
    public void Dispose()=>client.Dispose();
}
