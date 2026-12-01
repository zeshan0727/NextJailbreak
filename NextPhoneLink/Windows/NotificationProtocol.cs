using System.Buffers.Binary;
using System.Text;
namespace NextPhoneLink;
public sealed record PhoneNotice(uint Id,string AppId,string App,string Title,string Message,DateTime Received,bool Existing=false);
public sealed record PhoneApp(string AppId,string Name,string Version,string Source);
public static class NotificationProtocol {
    public static byte[] Request(uint id){
        var bytes=new byte[15];BinaryPrimitives.WriteUInt32LittleEndian(bytes.AsSpan(1),id);
        byte[] attributes={0,1,0,1,2,0,1,3,0,4};attributes.CopyTo(bytes,5);
        return bytes;
    }
    public static byte[] AppRequest(string app)=>new byte[]{1}.Concat(Encoding.UTF8.GetBytes(app)).Concat(new byte[]{0,0}).ToArray();
    public static bool TryAttributes(byte[] bytes,int start,int count,out Dictionary<byte,string> attributes){
        attributes=new();
        if(start<0||start>bytes.Length)return false;
        for(int i=0;i<count;i++){
            if(bytes.Length-start<3)return false;
            byte id=bytes[start];int size=BinaryPrimitives.ReadUInt16LittleEndian(bytes.AsSpan(start+1));start+=3;
            if(bytes.Length-start<size)return false;
            attributes[id]=Encoding.UTF8.GetString(bytes,start,size);start+=size;
        }
        return start==bytes.Length;
    }
    public static bool TryNotice(byte[] bytes,uint uid,out PhoneNotice? notice){
        notice=null;if(bytes.Length<5||bytes[0]!=0||BinaryPrimitives.ReadUInt32LittleEndian(bytes.AsSpan(1))!=uid)return false;
        if(!TryAttributes(bytes,5,4,out var attrs)||!attrs.TryGetValue(0,out var app)||string.IsNullOrWhiteSpace(app))return false;
        notice=new PhoneNotice(uid,app,app,attrs.GetValueOrDefault((byte)1,""),string.Join("\n",new[]{attrs.GetValueOrDefault((byte)2,""),attrs.GetValueOrDefault((byte)3,"")}.Where(x=>x.Length>0)),DateTime.Now);
        return true;
    }
    public static bool TryApp(byte[] bytes,string app,out string name){
        name="";if(bytes.Length<2||bytes[0]!=1)return false;
        int end=Array.IndexOf(bytes,(byte)0,1);
        if(end<0||Encoding.UTF8.GetString(bytes,1,end-1)!=app)return false;
        if(!TryAttributes(bytes,end+1,1,out var attrs))return false;
        name=attrs.GetValueOrDefault((byte)0,app);return true;
    }
}
