using System.Buffers.Binary;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Xml.Linq;
namespace NextPhoneLink;
public sealed class UsbLink {
    private const int Port=47833,MaxFrame=3*1024*1024;
    private readonly FileHub files;private readonly LinkStore notes;private readonly byte[] key;private readonly Action contact;private readonly Action<string>? authenticated;private readonly Func<string?>? preferredDevice;
    private CancellationTokenSource? stop;private Task? worker;
    public string Status {get;private set;}="USB disabled";
    public UsbLink(FileHub files,LinkStore notes,string token,Action contact,Action<string>? authenticated=null,Func<string?>? preferredDevice=null){this.files=files;this.notes=notes;key=Convert.FromHexString(token);this.contact=contact;this.authenticated=authenticated;this.preferredDevice=preferredDevice;}
    public void Start(){if(worker!=null&&!worker.IsCompleted)return;stop=new();worker=Task.Run(()=>Run(stop.Token));}
    public async Task Stop(){stop?.Cancel();if(worker!=null)try{await worker;}catch(OperationCanceledException){}stop?.Dispose();worker=null;Status="USB disabled";}
    private static async Task<TcpClient> Connect(CancellationToken ct){
        var tcp=new TcpClient(AddressFamily.InterNetwork);
        try{await tcp.ConnectAsync(IPAddress.Loopback,27015,ct);tcp.NoDelay=true;return tcp;}catch{tcp.Dispose();throw;}
    }
    private static XElement? Value(XElement? dict,string name){
        var nodes=dict?.Elements().ToArray()??Array.Empty<XElement>();
        for(int i=0;i+1<nodes.Length;i+=2)if(nodes[i].Name.LocalName=="key"&&nodes[i].Value==name)return nodes[i+1];return null;
    }
    private static async Task<XElement> Command(NetworkStream stream,string command,CancellationToken ct,int? device=null,int port=Port){
        var dict=new XElement("dict",new XElement("key","MessageType"),new XElement("string",command),new XElement("key","ClientVersionString"),new XElement("string","NextPhoneLink"),new XElement("key","ProgName"),new XElement("string","NextPhoneLink"),new XElement("key","kLibUSBMuxVersion"),new XElement("integer",3));
        if(device.HasValue)dict.Add(new XElement("key","DeviceID"),new XElement("integer",device.Value),new XElement("key","PortNumber"),new XElement("integer",unchecked((ushort)IPAddress.HostToNetworkOrder(unchecked((short)port)))));
        var xml=Encoding.UTF8.GetBytes("<?xml version=\"1.0\" encoding=\"UTF-8\"?><!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">"+new XElement("plist",new XAttribute("version","1.0"),dict).ToString(SaveOptions.DisableFormatting));
        var packet=new byte[16+xml.Length];BinaryPrimitives.WriteInt32LittleEndian(packet,packet.Length);BinaryPrimitives.WriteInt32LittleEndian(packet.AsSpan(4),1);BinaryPrimitives.WriteInt32LittleEndian(packet.AsSpan(8),8);BinaryPrimitives.WriteInt32LittleEndian(packet.AsSpan(12),1);xml.CopyTo(packet,16);
        await stream.WriteAsync(packet,ct);
        var header=new byte[16];await stream.ReadExactlyAsync(header,ct);
        int len=BinaryPrimitives.ReadInt32LittleEndian(header)-16;
        if(len<1||len>1024*1024||BinaryPrimitives.ReadInt32LittleEndian(header.AsSpan(8))!=8)throw new IOException("Unsupported Apple USB response");
        var body=new byte[len];await stream.ReadExactlyAsync(body,ct);
        using var reader=System.Xml.XmlReader.Create(new MemoryStream(body),new System.Xml.XmlReaderSettings{DtdProcessing=System.Xml.DtdProcessing.Ignore,XmlResolver=null});
        return XDocument.Load(reader).Root?.Element("dict")??throw new IOException("Invalid Apple USB response");
    }
    public static async Task<string[]> AttachedDeviceIds(CancellationToken ct){
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(TimeSpan.FromSeconds(5));
        using var client=await Connect(timeout.Token);
        var reply=await Command(client.GetStream(),"ListDevices",timeout.Token);
        return (Value(reply,"DeviceList")?.Elements("dict")??Enumerable.Empty<XElement>())
            .Select(d=>Value(d,"Properties")).Where(d=>Value(d,"ConnectionType")?.Value=="USB")
            .Select(d=>Value(d,"SerialNumber")?.Value??"").Where(x=>x.Length>=20&&x.Length<=64&&x.All(c=>Uri.IsHexDigit(c)||c=='-')).Distinct().ToArray();
    }
    // Direct USB-only tunnel to the selected test device. No PC listening socket.
    public static async Task<Stream> OpenDeviceStream(string udid,int port,CancellationToken ct){
        if(port!=8100 && port!=9100 && port!=47834 && port!=47835)throw new ArgumentOutOfRangeException(nameof(port));
        int id=0;
        using(var list=await Connect(ct)){
            var reply=await Command(list.GetStream(),"ListDevices",ct);
            foreach(var d in Value(reply,"DeviceList")?.Elements("dict")??Enumerable.Empty<XElement>()){
                var properties=Value(d,"Properties");
                if(Value(properties,"ConnectionType")?.Value=="USB"&&string.Equals(Value(properties,"SerialNumber")?.Value,udid,StringComparison.OrdinalIgnoreCase)&&int.TryParse(Value(d,"DeviceID")?.Value,out var found)&&found>0){id=found;break;}
            }
        }
        if(id==0)throw new IOException("Selected iPhone is no longer connected by USB.");
        var cable=await Connect(ct);
        try{
            var stream=cable.GetStream();var result=await Command(stream,"Connect",ct,id,port);
            if(Value(result,"Number")?.Value!="0")throw new IOException(port==47834?"Broadcast USB port 47834 unavailable (usbmux code "+(Value(result,"Number")?.Value??"unknown")+"). Start broadcast on iPhone.":port==47835?"Open Pair via USB in the iPhone app first.":"iPhone control agent unavailable.");
            return stream;
        }catch{cable.Dispose();throw;}
    }
    private static async Task<byte[]> ReadFrame(NetworkStream stream,CancellationToken ct){
        var header=new byte[4];await stream.ReadExactlyAsync(header,ct);int len=BinaryPrimitives.ReadInt32LittleEndian(header);
        if(len<28||len>MaxFrame)throw new IOException("Invalid USB frame");
        var body=new byte[len];await stream.ReadExactlyAsync(body,ct);return body;
    }
    private static async Task WriteFrame(NetworkStream stream,byte[] body,CancellationToken ct){
        if(body.Length>MaxFrame)throw new IOException("USB frame too large");var header=new byte[4];BinaryPrimitives.WriteInt32LittleEndian(header,body.Length);await stream.WriteAsync(header,ct);await stream.WriteAsync(body,ct);
    }
    private byte[] Seal(byte[] data,string aad){
        byte[] nonce=RandomNumberGenerator.GetBytes(12),cipher=new byte[data.Length],tag=new byte[16];using var aes=new AesGcm(key,16);aes.Encrypt(nonce,data,cipher,tag,Encoding.ASCII.GetBytes(aad));return nonce.Concat(cipher).Concat(tag).ToArray();
    }
    private byte[] Unseal(byte[] packet,string aad){
        var plain=new byte[packet.Length-28];using var aes=new AesGcm(key,16);aes.Decrypt(packet.AsSpan(0,12),packet.AsSpan(12,plain.Length),packet.AsSpan(packet.Length-16),plain,Encoding.ASCII.GetBytes(aad));return plain;
    }
    private async Task Run(CancellationToken ct){
        while(!ct.IsCancellationRequested){
            try{
                (int Id,string Serial)[] devices;
                using(var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct)){
                    timeout.CancelAfter(TimeSpan.FromSeconds(5));using var list=await Connect(timeout.Token);
                    var reply=await Command(list.GetStream(),"ListDevices",timeout.Token);
                    devices=(Value(reply,"DeviceList")?.Elements("dict")??Enumerable.Empty<XElement>()).Where(d=>Value(Value(d,"Properties"),"ConnectionType")?.Value=="USB").Select(d=>(Id:int.TryParse(Value(d,"DeviceID")?.Value,out var id)?id:0,Serial:Value(Value(d,"Properties"),"SerialNumber")?.Value??"")).Where(d=>d.Id>0).Distinct().ToArray();
                }
                if(devices.Length==0){Status="USB: connect trusted iPhone";}
                foreach(var device in devices.OrderByDescending(d=>string.Equals(d.Serial,preferredDevice?.Invoke(),StringComparison.OrdinalIgnoreCase))){
                    if(ct.IsCancellationRequested)break;
                    try{
                        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(TimeSpan.FromSeconds(3));using var cable=await Connect(timeout.Token);
                        using var stream=cable.GetStream();var reply=await Command(stream,"Connect",timeout.Token,device.Id);
                        if(Value(reply,"Number")?.Value!="0")throw new IOException("USB cable attached; app sync service unavailable");
                        var challenge=RandomNumberGenerator.GetBytes(32);await WriteFrame(stream,Seal(challenge,"NPLUSB-hello"),timeout.Token);
                        var proof=Unseal(await ReadFrame(stream,timeout.Token),"NPLUSB-proof");
                        if(!CryptographicOperations.FixedTimeEquals(challenge,proof))throw new CryptographicException("USB pairing mismatch");
                        Status="USB connected";authenticated?.Invoke(device.Serial);contact();
                        while(!ct.IsCancellationRequested){
                            using var requestTimeout=CancellationTokenSource.CreateLinkedTokenSource(ct);requestTimeout.CancelAfter(TimeSpan.FromSeconds(35));
                            var packet=await ReadFrame(stream,requestTimeout.Token);
                            var data=Unseal(packet,"NPLUSB-request");
                            var result=files.Exchange(data,notes,FileHub.FastChunk);
                            using var responseTimeout=CancellationTokenSource.CreateLinkedTokenSource(ct);responseTimeout.CancelAfter(TimeSpan.FromSeconds(30));
                            await WriteFrame(stream,Seal(packet.AsSpan(0,12).ToArray().Concat(result).ToArray(),"NPLUSB-response"),responseTimeout.Token);contact();
                        }
                    }catch(Exception ex) when(!ct.IsCancellationRequested){Status="USB: "+ex.Message;}
                }
            }catch(Exception ex) when(!ct.IsCancellationRequested){Status=ex is SocketException?"USB: Apple Mobile Device Service unavailable":"USB: "+ex.Message;}
            if(!ct.IsCancellationRequested)await Task.Delay(350,ct);
        }
    }
}
