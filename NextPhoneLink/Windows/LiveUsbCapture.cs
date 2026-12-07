using System.Buffers.Binary;
using System.IO;
using System.Security.Cryptography;
using System.Text;
namespace NextPhoneLink;

internal sealed class LiveUsbCapture : IDisposable
{
    private readonly Stream stream;
    private readonly byte[] key;
    private ulong sequence;
    private LiveUsbCapture(Stream stream,byte[] key){this.stream=stream;this.key=key;}
    private static byte[] Mac(byte[] key,string tag,byte[] challenge)=>HMACSHA256.HashData(key,Encoding.UTF8.GetBytes(tag).Concat(challenge).ToArray());
    public static async Task<LiveUsbCapture> Connect(string udid,byte[] secret,CancellationToken ct)
    {
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(TimeSpan.FromSeconds(5));
        var stream=await UsbLink.OpenDeviceStream(udid,47834,timeout.Token);
        try{
            var challenge=RandomNumberGenerator.GetBytes(32);
            await stream.WriteAsync(challenge.Concat(Mac(secret,"NPL-client",challenge)).ToArray(),timeout.Token);
            var proof=new byte[32];await stream.ReadExactlyAsync(proof,timeout.Token);
            if(!CryptographicOperations.FixedTimeEquals(proof,Mac(secret,"NPL-server",challenge)))throw new CryptographicException("Live USB mirror authentication failed.");
            return new LiveUsbCapture(stream,Mac(secret,"NPL-stream",challenge));
        }catch{stream.Dispose();throw;}
    }
    public async Task<byte[]> Capture(CancellationToken ct)
    {
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(TimeSpan.FromSeconds(10));
        var header=new byte[4];await stream.ReadExactlyAsync(header,timeout.Token);
        int size=BinaryPrimitives.ReadInt32BigEndian(header);
        if(size<29||size>2*1024*1024+28)throw new InvalidDataException("Invalid live frame size.");
        var packet=new byte[size];await stream.ReadExactlyAsync(packet,timeout.Token);
        var clear=new byte[size-28];var aad=new byte[8];BinaryPrimitives.WriteUInt64BigEndian(aad,++sequence);
        using var aes=new AesGcm(key,16);
        aes.Decrypt(packet.AsSpan(0,12),packet.AsSpan(12,clear.Length),packet.AsSpan(size-16,16),clear,aad);
        return clear;
    }
    public void Dispose(){stream.Dispose();CryptographicOperations.ZeroMemory(key);}
}
