using System.Runtime.InteropServices;
using System.Text;
using System.Security.Cryptography;
namespace NextPhoneLink;
internal static class LocalSecret {
    [StructLayout(LayoutKind.Sequential)] private struct Blob { public int Size;public IntPtr Data; }
    [DllImport("crypt32.dll",SetLastError=true,CharSet=CharSet.Unicode)] private static extern bool CryptProtectData(ref Blob input,string? description,IntPtr entropy,IntPtr reserved,IntPtr prompt,int flags,out Blob output);
    [DllImport("crypt32.dll",SetLastError=true,CharSet=CharSet.Unicode)] private static extern bool CryptUnprotectData(ref Blob input,IntPtr description,IntPtr entropy,IntPtr reserved,IntPtr prompt,int flags,out Blob output);
    [DllImport("kernel32.dll")] private static extern IntPtr LocalFree(IntPtr ptr);
    private static byte[] Transform(byte[] data,bool protect){
        var input=new Blob{Size=data.Length,Data=Marshal.AllocHGlobal(data.Length)};Blob output=default;
        try{
            Marshal.Copy(data,0,input.Data,data.Length);
            bool ok=protect?CryptProtectData(ref input,null,IntPtr.Zero,IntPtr.Zero,IntPtr.Zero,1,out output):CryptUnprotectData(ref input,IntPtr.Zero,IntPtr.Zero,IntPtr.Zero,IntPtr.Zero,1,out output);
            if(!ok)throw new CryptographicException("Windows could not access the protected API key.");
            var result=new byte[output.Size];Marshal.Copy(output.Data,result,0,result.Length);return result;
        }finally{for(int i=0;i<input.Size;i++)Marshal.WriteByte(input.Data,i,0);Marshal.FreeHGlobal(input.Data);if(output.Data!=IntPtr.Zero)LocalFree(output.Data);}
    }
    public static string Protect(string value)=>Convert.ToBase64String(Transform(Encoding.UTF8.GetBytes(value),true));
    public static string Unprotect(string value)=>Encoding.UTF8.GetString(Transform(Convert.FromBase64String(value),false));
}
