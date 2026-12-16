import Foundation
import Compression

enum HistoryArchive {
    private static let maxFile=160*1024*1024
    private static let maxTotal=640*1024*1024
    static func inputs(_ url:URL,staging:URL)throws->[URL] {
        let handle=try FileHandle(forReadingFrom:url)
        let head:Data?
        do {head=try handle.read(upToCount:4);try handle.close()}
        catch {try? handle.close();throw error}
        let isZip=head==Data([0x50,0x4B,0x03,0x04]) || head==Data([0x50,0x4B,0x05,0x06])
        if !isZip {
            if url.pathExtension.lowercased()=="zip" {throw ServiceFailure(message:"This ZIP could not be opened. Extract it in Files and select conversations.json.")}
            return [url] // Validate JSON by content, not by a provider's filename or UTI.
        }
        return try extract(url,staging:staging)
    }
    static func extract(_ url:URL,staging:URL)throws->[URL] {
        let invalid="Could not open the conversation files inside this ZIP. Extract it in Files and select conversations.json."
        let archive=try Data(contentsOf:url,options:.mappedIfSafe)
        let count=archive.count
        guard count>=22 else {throw ServiceFailure(message:invalid)}
        func u16(_ i:Int)->Int?{ArtifactZip.u16(archive,i)}
        func u32(_ i:Int)->Int?{ArtifactZip.u32(archive,i)}
        var eocd:Int?
        for i in stride(from:count-22,through:max(0,count-65_557),by:-1) {
            if u32(i)==0x06054b50,let comment=u16(i+20),i+22+comment==count{eocd=i;break}
        }
        guard let end=eocd,u16(end+4)==0,u16(end+6)==0,
              let entries=u16(end+10),entries<65535,u16(end+8)==entries,
              let offset=u32(end+16),let directorySize=u32(end+12),
              offset<0xffffffff,directorySize<0xffffffff,offset+directorySize<=end else{throw ServiceFailure(message:invalid)}
        try FileManager.default.createDirectory(at:staging,withIntermediateDirectories:true)
        var urls:[URL]=[],i=offset,total=0
        for _ in 0..<entries {
            try Task.checkCancellation()
            guard i+46<=offset+directorySize,u32(i)==0x02014b50,
                  let flag=u16(i+8),let method=u16(i+10),let crc=u32(i+16),
                  let compressed=u32(i+20),let expanded=u32(i+24),let names=u16(i+28),
                  let extra=u16(i+30),let comment=u16(i+32),let ext=u32(i+38),
                  let local=u32(i+42),i+46+names+extra+comment<=offset+directorySize else{throw ServiceFailure(message:invalid)}
            let nameBytes=archive.subdata(in:i+46..<i+46+names)
            i+=46+names+extra+comment
            guard let name=String(data:nameBytes,encoding:.utf8),
                  let leaf=name.split(separator:"/").last.map(String.init)?.lowercased(),
                  leaf.hasPrefix("conversations"),leaf.hasSuffix(".json") else{continue}
            guard !name.hasPrefix("/"),!name.contains("\\"),!name.split(separator:"/",omittingEmptySubsequences:false).contains(".."),
                  (ext>>16)&0xf000 != 0xa000,flag&1==0,[0,8].contains(method),
                  expanded>0,expanded<=maxFile,total+expanded<=maxTotal,compressed>0,compressed<=maxFile,
                  local+30<=offset,u32(local)==0x04034b50,u16(local+8)==method,
                  let localNames=u16(local+26),let localExtra=u16(local+28),
                  local+30+localNames+localExtra<=offset,
                  archive.subdata(in:local+30..<local+30+localNames)==nameBytes else{
                throw ServiceFailure(message:"A conversation archive entry is unsupported or too large. Extract the ZIP in Files, then select its conversations JSON directly.")
            }
            let start=local+30+localNames+localExtra
            guard start+compressed<=offset else{throw ServiceFailure(message:invalid)}
            let bytes=archive.subdata(in:start..<start+compressed)
            var data:Data
            if method==0 {
                guard compressed==expanded else{throw ServiceFailure(message:invalid)}
                data=bytes
            } else {
                data=Data(count:expanded+1)
                let length=data.withUnsafeMutableBytes{dst in bytes.withUnsafeBytes{src in
                    compression_decode_buffer(dst.bindMemory(to:UInt8.self).baseAddress!,expanded+1,src.bindMemory(to:UInt8.self).baseAddress!,compressed,nil,COMPRESSION_ZLIB)
                }}
                guard length==expanded else{throw ServiceFailure(message:invalid)}
                data.removeLast()
            }
            guard ArtifactZip.crc32(data)==UInt32(crc) else{throw ServiceFailure(message:"ZIP integrity check failed. Download your ChatGPT export again.")}
            let dest=staging.appendingPathComponent("conversations-"+String(urls.count)+".json")
            try data.write(to:dest,options:[.atomic])
            urls.append(dest);total+=expanded
        }
        guard !urls.isEmpty else {throw ServiceFailure(message:"No conversations JSON found in this ZIP. Select your ChatGPT account data export or its conversations.json file.")}
        return urls
    }
}
