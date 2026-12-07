using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
namespace NextPhoneLink;
internal static class CredentialVault {
    [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)] private struct Credential {
        public uint Flags,Type;
        public string TargetName,Comment;
        public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
        public uint CredentialBlobSize;
        public IntPtr CredentialBlob;
        public uint Persist,AttributeCount;
        public IntPtr Attributes;
        public string TargetAlias,UserName;
    }
    [DllImport("advapi32.dll",EntryPoint="CredWriteW",CharSet=CharSet.Unicode,SetLastError=true)] private static extern bool Write(ref Credential c,uint flags);
    [DllImport("advapi32.dll",EntryPoint="CredReadW",CharSet=CharSet.Unicode,SetLastError=true)] private static extern bool Read(string target,uint type,uint flags,out IntPtr c);
    [DllImport("advapi32.dll",EntryPoint="CredDeleteW",CharSet=CharSet.Unicode,SetLastError=true)] private static extern bool Delete(string target,uint type,uint flags);
    [DllImport("advapi32.dll")] private static extern void CredFree(IntPtr c);
    private static string Target(string path)=>"NextPhoneLink/AI/"+Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(System.IO.Path.GetFullPath(path).ToUpperInvariant())));
    public static bool Save(string path,AiConfig config){
        byte[] data=Encoding.UTF8.GetBytes(JsonSerializer.Serialize(config));
        if(data.Length>2560)return false;
        IntPtr ptr=Marshal.AllocHGlobal(data.Length);
        try{
            Marshal.Copy(data,0,ptr,data.Length);
            var c=new Credential{Type=1,TargetName=Target(path),Comment="Next Phone Link protected AI settings",CredentialBlobSize=(uint)data.Length,CredentialBlob=ptr,Persist=2,UserName="NextPhoneLink"};
            return Write(ref c,0)&&Load(path)==config;
        }finally{for(int i=0;i<data.Length;i++)Marshal.WriteByte(ptr,i,0);Marshal.FreeHGlobal(ptr);CryptographicOperations.ZeroMemory(data);}
    }
    public static AiConfig? Load(string path){
        if(!Read(Target(path),1,0,out var ptr))return null;
        try{
            var c=Marshal.PtrToStructure<Credential>(ptr);if(c.CredentialBlobSize==0||c.CredentialBlobSize>2560)return null;
            var bytes=new byte[(int)c.CredentialBlobSize];Marshal.Copy(c.CredentialBlob,bytes,0,bytes.Length);
            try{return JsonSerializer.Deserialize<AiConfig>(bytes);}finally{CryptographicOperations.ZeroMemory(bytes);}
        }finally{CredFree(ptr);}
    }
    public static void Remove(string path){Delete(Target(path),1,0);}
}
