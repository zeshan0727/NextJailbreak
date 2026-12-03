using System.Buffers.Binary;
using System.IO;
using System.Security.Cryptography;
using System.Text;
namespace NextPhoneLink;
internal static class UsbPairing
{
    private static byte[] Mac(byte[] key,string label,byte[] transcript)=>HMACSHA256.HashData(key,Encoding.UTF8.GetBytes(label).Concat(transcript).ToArray());
    public static async Task Pair(string udid,string credential,Func<string,bool> confirm,CancellationToken ct)
    {
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(ct);timeout.CancelAfter(TimeSpan.FromSeconds(90));
        using var stream=await UsbLink.OpenDeviceStream(udid,47835,timeout.Token);
        using var local=ECDiffieHellman.Create(ECCurve.NamedCurves.nistP256);
        var point=local.ExportParameters(false).Q;
        var client=new byte[]{4}.Concat(point.X!).Concat(point.Y!).ToArray();
        await stream.WriteAsync(client,timeout.Token);
        var phone=new byte[65];await stream.ReadExactlyAsync(phone,timeout.Token);
        if(phone[0]!=4)throw new CryptographicException("Invalid iPhone pairing key.");
        using var remote=ECDiffieHellman.Create(new ECParameters{Curve=ECCurve.NamedCurves.nistP256,Q=new ECPoint{X=phone[1..33],Y=phone[33..65]}});
        var shared=local.DeriveKeyFromHash(remote.PublicKey,HashAlgorithmName.SHA256);
        byte[]? key=null;
        try{
            var transcript=client.Concat(phone).ToArray();
            uint sas=BinaryPrimitives.ReadUInt32BigEndian(Mac(shared,"NPL-pair-compare-v1",transcript))%100_000_000;
            key=Mac(shared,"NPL-pair-key-v1",transcript);
            if(!confirm(sas.ToString("D8")))throw new OperationCanceledException("Pairing rejected.");
            var clear=Encoding.UTF8.GetBytes(credential);
            var packet=new byte[clear.Length+28];
            RandomNumberGenerator.Fill(packet.AsSpan(0,12));
            using var aes=new AesGcm(key,16);
            try{aes.Encrypt(packet.AsSpan(0,12),clear,packet.AsSpan(12,clear.Length),packet.AsSpan(12+clear.Length,16),Encoding.UTF8.GetBytes("NPL-pair-credential-v1"));}
            finally{CryptographicOperations.ZeroMemory(clear);}
            var header=new byte[4];BinaryPrimitives.WriteInt32BigEndian(header,packet.Length);
            await stream.WriteAsync(header,timeout.Token);await stream.WriteAsync(packet,timeout.Token);
            var ack=new byte[30];await stream.ReadExactlyAsync(ack,timeout.Token);
            var result=new byte[2];aes.Decrypt(ack.AsSpan(0,12),ack.AsSpan(12,2),ack.AsSpan(14,16),result,Encoding.UTF8.GetBytes("NPL-pair-ack-v1"));
            if(Encoding.UTF8.GetString(result)!="OK")throw new IOException("iPhone did not confirm saved pairing.");
        }finally{CryptographicOperations.ZeroMemory(shared);if(key!=null)CryptographicOperations.ZeroMemory(key);}
    }
}
