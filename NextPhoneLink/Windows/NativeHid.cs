using System.IO;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using Windows.Devices.Enumeration;
using Windows.Storage.Streams;

namespace NextPhoneLink;

// Native standards-based BLE accessory; no system touch injection or extra privileges.
// Reports only go to an explicitly selected, bonded, currently subscribed peer.
internal sealed class NativeHid : IDisposable
{
    private static Guid U(int n)=>Guid.Parse($"{n:x8}-0000-1000-8000-00805f9b34fb");
    private static IBuffer Buf(byte[] bytes){using var w=new DataWriter();w.WriteBytes(bytes);return w.DetachBuffer();}
    private const GattProtectionLevel Protect=GattProtectionLevel.EncryptionAndAuthenticationRequired;
    private GattServiceProvider? service;
    private GattLocalCharacteristic? mouse,keyboard;
    private readonly SemaphoreSlim gate=new(1,1);
    private string? selected;
    private bool disposed;
    private volatile bool suspended;
    private DateTime deadline;
    internal record Peer(string Id,string Name){public override string ToString()=>Name;}
    internal static readonly byte[] ReportMap={
        // Report 1: relative mouse, 3 buttons, X/Y and wheel.
        0x05,0x01,0x09,0x02,0xA1,0x01,0x85,0x01,0x09,0x01,0xA1,0x00,
        0x05,0x09,0x19,0x01,0x29,0x03,0x15,0x00,0x25,0x01,0x95,0x03,0x75,0x01,0x81,0x02,
        0x95,0x01,0x75,0x05,0x81,0x03,
        0x05,0x01,0x09,0x30,0x09,0x31,0x09,0x38,0x15,0x81,0x25,0x7F,0x75,0x08,0x95,0x03,0x81,0x06,0xC0,0xC0,
        // Report 2: keyboard modifier, reserved byte, six usages.
        0x05,0x01,0x09,0x06,0xA1,0x01,0x85,0x02,0x05,0x07,0x19,0xE0,0x29,0xE7,
        0x15,0x00,0x25,0x01,0x75,0x01,0x95,0x08,0x81,0x02,0x75,0x08,0x95,0x01,0x81,0x03,
        0x15,0x00,0x25,0x65,0x19,0x00,0x29,0x65,0x75,0x08,0x95,0x06,0x81,0x00,0xC0};
    public string Status=>service==null?"Not advertising":$"Bluetooth HID: {service.AdvertisementStatus}";
    public bool Armed=>!disposed&&!suspended&&selected!=null&&DateTime.UtcNow<deadline;
    private async Task<GattLocalCharacteristic> Characteristic(int id,GattLocalCharacteristicParameters p){
        var r=await service!.Service.CreateCharacteristicAsync(U(id),p);
        if(r.Error!=BluetoothError.Success)throw new IOException($"HID characteristic {id:x4}: {r.Error}");
        return r.Characteristic;
    }
    private Task<GattLocalCharacteristic> ReadOnly(int id,byte[] bytes)=>Characteristic(id,new(){
        CharacteristicProperties=GattCharacteristicProperties.Read,ReadProtectionLevel=Protect,StaticValue=Buf(bytes)});
    private async Task<GattLocalCharacteristic> Input(byte reportId,int len){
        var c=await Characteristic(0x2a4d,new(){CharacteristicProperties=GattCharacteristicProperties.Read|GattCharacteristicProperties.Notify,ReadProtectionLevel=Protect,WriteProtectionLevel=Protect});
        c.ReadRequested+=async(_,a)=>{var d=a.GetDeferral();try{var r=await a.GetRequestAsync();if(r!=null){if(r.Offset>len)r.RespondWithProtocolError(7);else r.RespondWithValue(Buf(new byte[len-(int)r.Offset]));}}catch{}finally{d.Complete();}};
        var desc=await c.CreateDescriptorAsync(U(0x2908),new GattLocalDescriptorParameters{ReadProtectionLevel=Protect,StaticValue=Buf(new byte[]{reportId,1})});
        if(desc.Error!=BluetoothError.Success)throw new IOException($"Report reference {reportId}: {desc.Error}");
        return c;
    }
    public async Task Start(){
        if(disposed)throw new ObjectDisposedException(nameof(NativeHid));
        if(service!=null)return;
        var adapter=await BluetoothAdapter.GetDefaultAsync();
        if(adapter==null||!adapter.IsLowEnergySupported||!adapter.IsPeripheralRoleSupported)throw new IOException("This Bluetooth adapter cannot act as a BLE peripheral.");
        var r=await GattServiceProvider.CreateAsync(U(0x1812));
        if(r.Error!=BluetoothError.Success)throw new IOException("Windows refused native HID service: "+r.Error);
        service=r.ServiceProvider;
        try{
            await ReadOnly(0x2a4a,new byte[]{0x11,0x01,0x00,0x02});
            await ReadOnly(0x2a4b,ReportMap);
            var control=await Characteristic(0x2a4c,new(){CharacteristicProperties=GattCharacteristicProperties.WriteWithoutResponse,WriteProtectionLevel=Protect});
            control.WriteRequested+=async(_,a)=>{var d=a.GetDeferral();try{var req=await a.GetRequestAsync();if(req==null)return;
                using var read=DataReader.FromBuffer(req.Value);
                if(req.Offset==0&&read.UnconsumedBufferLength==1&&a.Session.DeviceId.Id==selected){var value=read.ReadByte();if(value==0){suspended=true;selected=null;}else if(value==1)suspended=false;}
            }catch{}finally{d.Complete();}};
            mouse=await Input(1,4);keyboard=await Input(2,8);
            if(disposed)throw new ObjectDisposedException(nameof(NativeHid));
            service.StartAdvertising(new(){IsConnectable=true,IsDiscoverable=true});
        }catch{Dispose();throw;}
    }
    public async Task<Peer[]> Peers(){
        if(mouse==null||keyboard==null)return Array.Empty<Peer>();
        var ids=mouse.SubscribedClients.Select(x=>x.Session.DeviceId.Id)
            .Concat(keyboard.SubscribedClients.Select(x=>x.Session.DeviceId.Id)).Distinct().ToArray();
        var peers=new List<Peer>();
        foreach(var id in ids){
            try{
                var info=await DeviceInformation.CreateFromIdAsync(id);
                if(info.Pairing.IsPaired&&!string.IsNullOrWhiteSpace(info.Name)){peers.Add(new(id,info.Name));continue;}
            }catch{}
            try{using var device=await BluetoothLEDevice.FromIdAsync(id);
                if(device!=null&&device.DeviceInformation.Pairing.IsPaired&&!string.IsNullOrWhiteSpace(device.Name))peers.Add(new(id,device.Name));
            }catch{}
        }
        return peers.ToArray();
    }
    public async Task Arm(Peer peer){
        if(!(await Peers()).Any(x=>x.Id==peer.Id))throw new IOException("Selected device is not a bonded HID subscriber.");
        selected=peer.Id;deadline=DateTime.UtcNow.AddMinutes(5);suspended=false;
        await Release();
    }
    private async Task Send(GattLocalCharacteristic? c,byte[] data,bool neutral=false){
        string? id=selected;
        if(disposed||id==null||(!neutral&&!Armed))throw new IOException("Native HID session is not armed or has expired.");
        if(c==null)throw new IOException("HID characteristic unavailable.");
        var peer=c.SubscribedClients.FirstOrDefault(x=>x.Session.DeviceId.Id==id);
        if(peer==null)throw new IOException("Selected iPhone has not subscribed to this report.");
        var result=await c.NotifyValueAsync(Buf(data),peer);
        if(result.Status!=GattCommunicationStatus.Success)throw new IOException("Bluetooth report failed: "+result.Status);
    }
    internal static byte[] MouseReport(int buttons,int dx,int dy,int wheel)=>new[]{
        (byte)(buttons&7),unchecked((byte)(sbyte)Math.Clamp(dx,-127,127)),unchecked((byte)(sbyte)Math.Clamp(dy,-127,127)),unchecked((byte)(sbyte)Math.Clamp(wheel,-127,127))};
    public async Task Mouse(int buttons,int dx,int dy,int wheel){
        await gate.WaitAsync();try{await Send(mouse,MouseReport(buttons,dx,dy,wheel));}finally{gate.Release();}
    }
    public async Task Release(){
        await gate.WaitAsync();try{if(selected!=null){try{await Send(mouse,new byte[4],true);}catch{}try{await Send(keyboard,new byte[8],true);}catch{}}}finally{gate.Release();}
    }
    public async Task Disarm(){await Release();selected=null;deadline=default;}
    private static (byte usage,byte modifier) Key(char c){
        if(c>='a'&&c<='z')return((byte)(4+c-'a'),0);
        if(c>='A'&&c<='Z')return((byte)(4+c-'A'),2);
        if(c>='1'&&c<='9')return((byte)(30+c-'1'),0);
        if(c=='0')return(39,0);if(c==' ')return(44,0);if(c=='\n')return(40,0);if(c=='\b')return(42,0);
        const string plain="-=[]\\;'\x60,./",shifted="_+{}|:\"~<>?",digits="!@#$%^&*()";
        byte[] keys={45,46,47,48,49,51,52,53,54,55,56};int i=plain.IndexOf(c);if(i>=0)return(keys[i],0);
        i=shifted.IndexOf(c);if(i>=0)return(keys[i],2);i=digits.IndexOf(c);if(i>=0)return((byte)(30+i),2);
        throw new IOException("Use ASCII letters, numbers or punctuation for this test.");
    }
    public async Task Type(string text){
        if(text.Length<1||text.Length>64)throw new IOException("Enter 1–64 characters.");
        var keys=text.Select(Key).ToArray();
        await gate.WaitAsync();try{
            foreach(var k in keys){await Send(keyboard,new byte[]{k.modifier,0,k.usage,0,0,0,0,0});await Task.Delay(30);await Send(keyboard,new byte[8]);await Task.Delay(30);}
        }finally{if(selected!=null)try{await Send(keyboard,new byte[8],true);}catch{}gate.Release();}
    }
    public void Dispose(){disposed=true;selected=null;deadline=default;try{service?.StopAdvertising();}catch{}service=null;mouse=null;keyboard=null;}
}
