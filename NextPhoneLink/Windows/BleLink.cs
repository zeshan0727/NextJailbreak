using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using Windows.Storage.Streams;
namespace NextPhoneLink;
public sealed class BleLink
{
    private readonly LinkStore store;
    private readonly byte[] key;
    private readonly Action contact;
    private readonly object gate = new();
    private GattServiceProvider? provider;
    private GattLocalCharacteristic? characteristic;
    private sealed class Transfer { public List<byte> Input = new(); public byte[] Output = Array.Empty<byte>(); public int Offset; public DateTime Seen; }
    private readonly Dictionary<string,Transfer> transfers = new();
    public string Status { get; private set; } = "Starting Bluetooth";
    public BleLink(LinkStore store, string token, Action contact) { this.store=store; key=Convert.FromHexString(token); this.contact=contact; }
    public async Task Start()
    {
        try {
            var adapter = await BluetoothAdapter.GetDefaultAsync();
            if (adapter == null || !adapter.IsLowEnergySupported || !adapter.IsPeripheralRoleSupported) { Status="Bluetooth LE peripheral mode unavailable"; return; }
            string hex=Convert.ToHexString(SHA256.HashData(key).AsSpan(0,16));
            var result=await GattServiceProvider.CreateAsync(Guid.ParseExact(hex,"N"));
            if(result.Error!=BluetoothError.Success) { Status="Bluetooth: "+result.Error; return; }
            provider=result.ServiceProvider;
            var p=new GattLocalCharacteristicParameters { CharacteristicProperties=GattCharacteristicProperties.Read|GattCharacteristicProperties.Write, ReadProtectionLevel=GattProtectionLevel.Plain, WriteProtectionLevel=GattProtectionLevel.Plain };
            var c=await provider.Service.CreateCharacteristicAsync(Guid.Parse("d953735d-5e9f-44f3-a4e1-e2f996350e01"),p);
            if(c.Error!=BluetoothError.Success) { Status="Bluetooth: "+c.Error; return; }
            characteristic=c.Characteristic;
            characteristic.ReadRequested+=Read;
            characteristic.WriteRequested+=Write;
            provider.AdvertisementStatusChanged += (_,a) => Status="Bluetooth: "+a.Status;
            provider.StartAdvertising(new GattServiceProviderAdvertisingParameters { IsConnectable=true, IsDiscoverable=true });
            Status="Bluetooth: "+provider.AdvertisementStatus;
        } catch(Exception ex) { Status="Bluetooth unavailable: "+ex.Message; }
    }
    private Transfer Get(string id) {
        foreach(var k in transfers.Where(p=>DateTime.UtcNow-p.Value.Seen>TimeSpan.FromMinutes(2)).Select(p=>p.Key).ToArray()) transfers.Remove(k);
        if(!transfers.TryGetValue(id,out var t)) { if(transfers.Count>=8) throw new InvalidOperationException(); transfers[id]=t=new Transfer(); }
        t.Seen=DateTime.UtcNow; return t;
    }
    private byte[] Exchange(byte[] packet) {
        if(packet.Length<28) throw new CryptographicException();
        var plain=new byte[packet.Length-28];
        using var aes=new AesGcm(key,16);
        aes.Decrypt(packet.AsSpan(0,12),packet.AsSpan(12,plain.Length),packet.AsSpan(packet.Length-16),plain,Encoding.ASCII.GetBytes("NPL1-request"));
        var input=JsonSerializer.Deserialize<Envelope>(plain,LinkStore.Json) ?? throw new InvalidOperationException();
        var merged=store.Merge(input.Items);
        var json=JsonSerializer.SerializeToUtf8Bytes(new Envelope(merged),LinkStore.Json);
        if(json.Length>65500) throw new InvalidOperationException("Bluetooth snapshot too large; use Wi-Fi");
        var body=packet.AsSpan(0,12).ToArray().Concat(json).ToArray();
        byte[] nonce=RandomNumberGenerator.GetBytes(12), cipher=new byte[body.Length], tag=new byte[16];
        aes.Encrypt(nonce,body,cipher,tag,Encoding.ASCII.GetBytes("NPL1-response"));
        contact(); return nonce.Concat(cipher).Concat(tag).ToArray();
    }
    private async void Write(GattLocalCharacteristic sender,GattWriteRequestedEventArgs args) {
        var def=args.GetDeferral();
        try {
            var req=await args.GetRequestAsync(); if(req==null)return;
            try {
                var bytes=new byte[checked((int)req.Value.Length)]; using(var reader=DataReader.FromBuffer(req.Value)) reader.ReadBytes(bytes);
                if(bytes.Length<1||req.Offset!=0)throw new InvalidOperationException();
                lock(gate) {
                    var t=Get(args.Session.DeviceId.Id);
                    switch(bytes[0]) {
                    case 0: t.Input.Clear();t.Output=Array.Empty<byte>();t.Offset=0;break;
                    case 1: if(t.Input.Count+bytes.Length-1>65536)throw new InvalidOperationException();t.Input.AddRange(bytes.Skip(1));break;
                    case 2: t.Output=Exchange(t.Input.ToArray());t.Input.Clear();t.Offset=0;break;
                    default: throw new InvalidOperationException();
                    }
                }
                req.Respond();
            } catch { req.RespondWithProtocolError(0x0E); }
        } catch { } finally { def.Complete(); }
    }
    private async void Read(GattLocalCharacteristic sender,GattReadRequestedEventArgs args) {
        var def=args.GetDeferral();
        try {
            var req=await args.GetRequestAsync();if(req==null)return;
            try {
                byte[] frame;
                lock(gate) {
                    var t=Get(args.Session.DeviceId.Id);
                    if(req.Offset!=0||t.Output.Length==0||t.Offset>=t.Output.Length)throw new InvalidOperationException();
                    int n=Math.Min(Math.Max(1,Math.Min(180,(int)args.Session.MaxPduSize-3)),t.Output.Length-t.Offset);
                    frame=new byte[n+1];frame[0]=(byte)(t.Offset+n==t.Output.Length?1:0);
                    Array.Copy(t.Output,t.Offset,frame,1,n);t.Offset+=n;
                }
                using var writer=new DataWriter();writer.WriteBytes(frame);req.RespondWithValue(writer.DetachBuffer());
            } catch { req.RespondWithProtocolError(0x0E); }
        } catch { } finally { def.Complete(); }
    }
    public void Stop(){provider?.StopAdvertising();if(characteristic!=null){characteristic.ReadRequested-=Read;characteristic.WriteRequested-=Write;}lock(gate)transfers.Clear();}
}
