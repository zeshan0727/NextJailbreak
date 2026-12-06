using System.IO;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Logging;
namespace NextPhoneLink;
public sealed class LinkServer
{
    public const int Port = 47832;
    private readonly string token;
    private readonly X509Certificate2 certificate;
    private readonly LinkStore store;
    public FileHub Files {get;}
    private WebApplication? app;
    private long lastContact,lastUsbContact;
    private BleLink? ble;
    private UsbLink? usb;
    private readonly string usbPairMarker;
    private string? pairedUsbId;
    public string? PairedUsbId=>Volatile.Read(ref pairedUsbId);
    public void RememberUsbDevice(string id){
        if(id.Length<20||id.Length>64||!id.All(c=>Uri.IsHexDigit(c)||c=='-'))return;
        if(string.Equals(PairedUsbId,id,StringComparison.OrdinalIgnoreCase))return;
        try{File.WriteAllText(usbPairMarker,id);Volatile.Write(ref pairedUsbId,id);}catch(IOException){}catch(UnauthorizedAccessException){}
    }
    public bool HasPairedUsb=>File.Exists(usbPairMarker);
    public string UsbStatus=>usb?.Status??"USB disabled";
    public void StartUsb(){usb??=new UsbLink(Files,store,token,()=>{Transport="USB";var now=DateTime.UtcNow.Ticks;Interlocked.Exchange(ref lastUsbContact,now);Interlocked.Exchange(ref lastContact,now);try{if(!File.Exists(usbPairMarker))File.WriteAllText(usbPairMarker,"Authenticated USB");}catch(IOException){}catch(UnauthorizedAccessException){} },RememberUsbDevice,()=>PairedUsbId);usb.Start();}
    public async Task StopUsb(){if(usb!=null)await usb.Stop();}
    public Task SignalBluetoothChange()=>ble?.SignalChange()??Task.CompletedTask;
    public string BluetoothStatus => ble?.Status ?? "Bluetooth starting";
    public string WiFiStatus {get;private set;} = "Wi-Fi disabled";
    public string Transport {get;private set;} = "Wi-Fi";
    public async Task StartBluetooth() { if(ble?.Status.StartsWith("Bluetooth: Started")==true)return;ble?.Stop();ble = new BleLink(store, Files, token, () => { Transport = "Bluetooth"; Interlocked.Exchange(ref lastContact, DateTime.UtcNow.Ticks); }); await ble.Start(); }
    public DateTime? LastUsbContact { get { long t=Interlocked.Read(ref lastUsbContact);return t==0?null:new DateTime(t,DateTimeKind.Utc); } }
    public DateTime? LastContact { get { long t = Interlocked.Read(ref lastContact); return t == 0 ? null : new DateTime(t, DateTimeKind.Utc); } }
    public string Device { get; }
    internal byte[] MirrorSecret()=>SHA256.HashData(Encoding.UTF8.GetBytes("NPL-MIRROR-1:"+token));
    public LinkServer(string folder, LinkStore store)
    {
        this.store = store; usbPairMarker=Path.Combine(folder,"usb-authenticated"); Files = new FileHub(Path.Combine(folder,"transfers"));
        try{if(File.Exists(usbPairMarker)){var id=File.ReadAllText(usbPairMarker).Trim();if(id.Length>=20&&id.Length<=64&&id.All(c=>Uri.IsHexDigit(c)||c=='-'))pairedUsbId=id;}}catch(IOException){}catch(UnauthorizedAccessException){}
        token = ReadOrCreate(Path.Combine(folder, "pairing-token"), () => Convert.ToHexString(RandomNumberGenerator.GetBytes(32)).ToLowerInvariant());
        Device = ReadOrCreate(Path.Combine(folder, "device-id"), () => Guid.NewGuid().ToString());
        string pfx = Path.Combine(folder, "identity.pfx");
        string password = ReadOrCreate(Path.Combine(folder, "identity-password"), () => Convert.ToHexString(RandomNumberGenerator.GetBytes(32)));
        if (!File.Exists(pfx)) {
            using var rsa = RSA.Create(2048);
            var req = new CertificateRequest("CN=Next Phone Link", rsa, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
            req.CertificateExtensions.Add(new X509BasicConstraintsExtension(false, false, 0, true));
            req.CertificateExtensions.Add(new X509KeyUsageExtension(X509KeyUsageFlags.DigitalSignature | X509KeyUsageFlags.KeyEncipherment, true));
            req.CertificateExtensions.Add(new X509EnhancedKeyUsageExtension(new OidCollection { new Oid("1.3.6.1.5.5.7.3.1") }, false));
            using var cert = req.CreateSelfSigned(DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddYears(5));
            File.WriteAllBytes(pfx, cert.Export(X509ContentType.Pfx, password));
        }
        certificate = new X509Certificate2(pfx, password, X509KeyStorageFlags.EphemeralKeySet);
    }
    private static string ReadOrCreate(string path, Func<string> create) { if (File.Exists(path)) return File.ReadAllText(path); var v = create(); File.WriteAllText(path, v); return v; }
    public static string[] Addresses() => NetworkInterface.GetAllNetworkInterfaces().Where(n => n.OperationalStatus == OperationalStatus.Up && n.NetworkInterfaceType != NetworkInterfaceType.Loopback)
        .OrderByDescending(n => n.NetworkInterfaceType == NetworkInterfaceType.Wireless80211)
        .SelectMany(n => n.GetIPProperties().UnicastAddresses).Select(a => a.Address).Where(a => a.AddressFamily == AddressFamily.InterNetwork && !IPAddress.IsLoopback(a)).Select(a => a.ToString()).Distinct().ToArray();
    public string PairingCode(string ip) => $"NPL1|{ip}|{token}|{Convert.ToHexString(SHA256.HashData(certificate.RawData)).ToLowerInvariant()}";
    public async Task Start()
    {
        var builder = WebApplication.CreateSlimBuilder(new WebApplicationOptions { Args = Array.Empty<string>() });
        builder.Logging.ClearProviders();
        builder.WebHost.ConfigureKestrel(k => { k.Limits.MaxRequestBodySize = 16 * 1024 * 1024; k.Listen(IPAddress.Any, Port, o => o.UseHttps(certificate)); });
        app = builder.Build();
        app.MapPost("/sync", async (HttpContext ctx) => {
            var actual = Encoding.UTF8.GetBytes(ctx.Request.Headers.Authorization.ToString());
            var expected = Encoding.UTF8.GetBytes("Bearer " + token);
            if (!CryptographicOperations.FixedTimeEquals(actual, expected)) return Results.Unauthorized();
            try {
                using var body = new MemoryStream(); await ctx.Request.Body.CopyToAsync(body,ctx.RequestAborted);
                var result = Files.Exchange(body.ToArray(),store,FileHub.FastChunk);
                Transport = "Wi-Fi"; Interlocked.Exchange(ref lastContact, DateTime.UtcNow.Ticks);
                return Results.Bytes(result,"application/json");
            } catch (System.Text.Json.JsonException) { return Results.BadRequest(); }
              catch (InvalidDataException) { return Results.BadRequest(); }
              catch (IOException) { return Results.StatusCode(507); }
        });
        await app.StartAsync(); WiFiStatus = "Wi-Fi listening on port 47832";
    }
    public async Task Stop() { await StopUsb();ble?.Stop(); if (app != null) { await app.StopAsync(); await app.DisposeAsync(); } certificate.Dispose(); }
}
