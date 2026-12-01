using System.Buffers.Binary;
using System.IO;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using Windows.Devices.Enumeration;
using Windows.Storage.Streams;
namespace NextPhoneLink;

// Dedicated BLE central. Never changes the custom file transfer transport.
public sealed class AncsLink : IDisposable {
    public static readonly Guid ServiceId=Guid.Parse("7905F431-B5CE-4E99-A40F-4B1E122D00D0");
    private static readonly Guid SourceId=Guid.Parse("9FBF120D-6301-42D9-8C58-25E699A21DBD");
    private static readonly Guid ControlId=Guid.Parse("69D1D8F3-45E1-49A8-9821-9BBDFDAAD9D9");
    private static readonly Guid DataId=Guid.Parse("22EAC6E9-24D6-4BB5-BE44-B36ACE7C7BFB");
    private BluetoothLEDevice? device;
    private GattDeviceService? service;
    private GattSession? session;
    private GattCharacteristic? source,control,data;
    private readonly SemaphoreSlim serial=new(1,1);
    private readonly object gate=new();
    private readonly Dictionary<string,string> appNames=new();
    private readonly Dictionary<uint,PhoneNotice> notices=new();
    private readonly Dictionary<uint,int> revisions=new();
    private CancellationTokenSource stop=new();
    private TaskCompletionSource<byte[]>? pending;
    private Func<byte[],bool>? complete;
    private readonly List<byte> buffer=new();
    private int queued,epoch;
    private volatile bool connected;
    public bool Connected=>connected;
    public string Status {get;private set;}="Notification sharing off";
    public event Action? Changed;
    public event Action<PhoneNotice>? Received;
    public PhoneNotice[] Snapshot(){lock(gate)return notices.Values.OrderByDescending(n=>n.Received).ToArray();}
    public PhoneApp[] Apps(){lock(gate)return appNames.OrderBy(x=>x.Value).Select(x=>new PhoneApp(x.Key,x.Value,"","Notification discovered")).ToArray();}
    public void Clear(){lock(gate){notices.Clear();revisions.Clear();}Changed?.Invoke();}
    public static async Task<DeviceInformation[]> PairedDevices(){
        var devices=await DeviceInformation.FindAllAsync(BluetoothLEDevice.GetDeviceSelectorFromPairingState(true));
        return devices.OrderBy(d=>d.Name).ToArray();
    }
    public async Task Connect(string id){
        Disconnect();
        int run=epoch;
        var ct=stop.Token;
        Status="Connecting to selected iPhone…";Changed?.Invoke();
        try{
            device=await BluetoothLEDevice.FromIdAsync(id);
            ct.ThrowIfCancellationRequested();
            if(device==null||!device.DeviceInformation.Pairing.IsPaired)throw new InvalidOperationException("Pair the iPhone in Windows Bluetooth settings first.");
            device.ConnectionStatusChanged+=ConnectionChanged;
            var services=await device.GetGattServicesForUuidAsync(ServiceId,BluetoothCacheMode.Uncached);
            ct.ThrowIfCancellationRequested();
            if(services.Status!=GattCommunicationStatus.Success||services.Services.Count==0)throw new InvalidOperationException("ANCS unavailable. Unlock iPhone, pair in Bluetooth settings and allow Share System Notifications.");
            service=services.Services[0];foreach(var extra in services.Services.Skip(1))extra.Dispose();
            session=service.Session;session.MaintainConnection=true;
            async Task<GattCharacteristic> Find(Guid uuid){
                var result=await service.GetCharacteristicsForUuidAsync(uuid,BluetoothCacheMode.Uncached);
                ct.ThrowIfCancellationRequested();
                if(result.Status!=GattCommunicationStatus.Success||result.Characteristics.Count==0)throw new InvalidOperationException("Notification characteristic unavailable. Check iPhone permissions.");
                return result.Characteristics[0];
            }
            source=await Find(SourceId);control=await Find(ControlId);data=await Find(DataId);
            data.ValueChanged+=DataChanged;source.ValueChanged+=SourceChanged;
            var ds=await data.WriteClientCharacteristicConfigurationDescriptorAsync(GattClientCharacteristicConfigurationDescriptorValue.Notify);
            if(ds!=GattCommunicationStatus.Success)throw new InvalidOperationException("Allow system notifications on the iPhone. Data subscription: "+ds);
            connected=true;
            var ns=await source.WriteClientCharacteristicConfigurationDescriptorAsync(GattClientCharacteristicConfigurationDescriptorValue.Notify);
            if(ns!=GattCommunicationStatus.Success)throw new InvalidOperationException("Notification subscription: "+ns);
            ct.ThrowIfCancellationRequested();
            Status="Bluetooth notifications connected";Changed?.Invoke();
        }catch(Exception ex){
            if(run==epoch){Disconnect();Status="Notification link: "+ex.Message;Changed?.Invoke();}
        }
    }
    private void ConnectionChanged(BluetoothLEDevice sender,object args){
        if(sender!=device)return;
        if(sender.ConnectionStatus==BluetoothConnectionStatus.Disconnected){
            connected=false;Status="Bluetooth notification link disconnected";Changed?.Invoke();
        }
    }
    private static byte[] Bytes(IBuffer value){using var reader=DataReader.FromBuffer(value);var bytes=new byte[(int)value.Length];reader.ReadBytes(bytes);return bytes;}
    private void DataChanged(GattCharacteristic sender,GattValueChangedEventArgs args){
        if(sender!=data)return;
        var packet=Bytes(args.CharacteristicValue);
        lock(gate){
            if(pending==null)return;
            if(buffer.Count+packet.Length>32768){pending.TrySetException(new InvalidDataException("ANCS response too large"));return;}
            buffer.AddRange(packet);
            var value=buffer.ToArray();
            if(complete?.Invoke(value)==true)pending.TrySetResult(value);
        }
    }
    private async Task<byte[]> Query(byte[] request,Func<byte[],bool> ready,CancellationToken ct){
        var c=control??throw new InvalidOperationException("ANCS disconnected");
        var waiter=new TaskCompletionSource<byte[]>(TaskCreationOptions.RunContinuationsAsynchronously);
        lock(gate){buffer.Clear();complete=ready;pending=waiter;}
        try{
            using var writer=new DataWriter();writer.WriteBytes(request);
            var status=await c.WriteValueAsync(writer.DetachBuffer(),GattWriteOption.WriteWithResponse);
            if(status!=GattCommunicationStatus.Success)throw new IOException("ANCS request failed: "+status);
            return await waiter.Task.WaitAsync(TimeSpan.FromSeconds(10),ct);
        }finally{lock(gate){if(pending==waiter){pending=null;complete=null;buffer.Clear();}}}
    }
    private async void SourceChanged(GattCharacteristic sender,GattValueChangedEventArgs args){
        if(sender!=source||!connected)return;
        var bytes=Bytes(args.CharacteristicValue);if(bytes.Length!=8)return;
        byte kind=bytes[0],flags=bytes[1];if(kind>2)return;
        uint id=BinaryPrimitives.ReadUInt32LittleEndian(bytes.AsSpan(4));int rev;
        lock(gate){rev=revisions.GetValueOrDefault(id)+1;revisions[id]=rev;if(kind==2)notices.Remove(id);}
        if(kind==2){Changed?.Invoke();return;}
        if(Interlocked.Increment(ref queued)>256){Interlocked.Decrement(ref queued);return;}
        var ct=stop.Token;bool held=false;
        try{
            await serial.WaitAsync(ct);held=true;
            if(!connected||ct.IsCancellationRequested)return;
            lock(gate){if(revisions.GetValueOrDefault(id)!=rev)return;}
            var raw=await Query(NotificationProtocol.Request(id,flags),b=>NotificationProtocol.TryNotice(b,id,out _,flags),ct);
            if(!NotificationProtocol.TryNotice(raw,id,out var notice,flags)||notice==null)return;
            string name;lock(gate)name=appNames.GetValueOrDefault(notice.AppId,"");
            if(name.Length==0){
                try{var app=notice.AppId;var appRaw=await Query(NotificationProtocol.AppRequest(app),b=>NotificationProtocol.TryApp(b,app,out _),ct);NotificationProtocol.TryApp(appRaw,app,out name);}
                catch(OperationCanceledException){throw;}catch{name=notice.AppId;}
            }
            ct.ThrowIfCancellationRequested();
            notice=notice with{App=string.IsNullOrWhiteSpace(name)?notice.AppId:name,Existing=(flags&4)!=0};
            lock(gate){
                if(revisions.GetValueOrDefault(id)!=rev)return;
                appNames[notice.AppId]=notice.App;
                notices[id]=notice;
                while(notices.Count>500)notices.Remove(notices.Values.OrderBy(x=>x.Received).First().Id);
            }
            Changed?.Invoke();if(kind==0&&!notice.Existing)Received?.Invoke(notice);
        }catch(OperationCanceledException){}catch(Exception ex){if(!ct.IsCancellationRequested){Status="Notification retrieval: "+ex.Message;Changed?.Invoke();}}
        finally{if(held)serial.Release();Interlocked.Decrement(ref queued);}
    }
    public async Task PerformAction(PhoneNotice selected,byte action){
        var ct=stop.Token;
        await serial.WaitAsync(ct);
        try{
            ct.ThrowIfCancellationRequested();
            PhoneNotice current;
            lock(gate){
                if(!connected||!notices.TryGetValue(selected.Id,out var latest)||latest!=selected)throw new InvalidOperationException("This notification has changed or expired. Reopen it.");
                current=latest;
            }
            if(action>1||string.IsNullOrEmpty(action==0?current.PositiveAction:current.NegativeAction))throw new InvalidOperationException("This action is not available.");
            var c=control??throw new InvalidOperationException("Notification link disconnected.");
            using var writer=new DataWriter();writer.WriteBytes(NotificationProtocol.ActionRequest(current.Id,action));
            var status=await c.WriteValueAsync(writer.DetachBuffer(),GattWriteOption.WriteWithResponse);
            if(status!=GattCommunicationStatus.Success)throw new IOException("iPhone action rejected: "+status);
        }finally{serial.Release();}
    }
    public void Disconnect(){
        epoch++;connected=false;stop.Cancel();stop.Dispose();stop=new();
        if(source!=null)source.ValueChanged-=SourceChanged;
        if(data!=null)data.ValueChanged-=DataChanged;
        if(device!=null)device.ConnectionStatusChanged-=ConnectionChanged;
        if(session!=null)session.MaintainConnection=false;
        service?.Dispose();device?.Dispose();source=null;control=null;data=null;session=null;service=null;device=null;
        lock(gate){pending?.TrySetCanceled();pending=null;complete=null;buffer.Clear();notices.Clear();revisions.Clear();appNames.Clear();}
        Status="Notification sharing off";Changed?.Invoke();
    }
    public void Dispose()=>Disconnect();
}
