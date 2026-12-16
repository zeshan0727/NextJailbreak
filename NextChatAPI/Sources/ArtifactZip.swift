import Foundation
import Compression

enum ArtifactZip {
    static let packageExtensions:Set<String>=["deb","ipa","tipa","exe","msi","pkg","dmg","sha256"]
    static func u16(_ d:Data,_ i:Int)->Int? {
        guard i>=0,i+2<=d.count else{return nil}
        return Int(d[i]) | (Int(d[i+1])<<8)
    }
    static func u32(_ d:Data,_ i:Int)->Int? {
        guard i>=0,i+4<=d.count else{return nil}
        return Int(d[i]) | (Int(d[i+1])<<8) | (Int(d[i+2])<<16) | (Int(d[i+3])<<24)
    }
    private static let table:[UInt32]=(0..<256).map{n in
        var c=UInt32(n)
        for _ in 0..<8{c=(c&1 != 0) ? (0xedb88320 ^ (c>>1)) : c>>1}
        return c
    }
    static func crc32(_ data:Data)->UInt32 {
        var c:UInt32=0xffffffff
        for b in data{c=table[Int((c^UInt32(b))&255)] ^ (c>>8)}
        return c^0xffffffff
    }
    static func safeName(_ value:String)->String {
        let allowed=CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"-_."))
        let s=value.unicodeScalars.map{allowed.contains($0) ? String($0):"_"}.joined()
        return String(s.prefix(120)).trimmingCharacters(in:CharacterSet(charactersIn:"."))
    }
    // Read central directory, never extract executable paths or directory trees.
    // Only regular package files are copied as inert files to the downloads folder.
    static func extract(_ archive:URL,into folder:URL,prefix:String)throws->[URL] {
        let d=try Data(contentsOf:archive,options:.mappedIfSafe)
        guard d.count>=22 else{return []}
        let lower=max(0,d.count-65_557)
        var eocd:Int?
        for i in stride(from:d.count-22,through:lower,by:-1) {
            if u32(d,i)==0x06054b50, let comment=u16(d,i+20),i+22+comment==d.count {eocd=i;break}
        }
        guard let end=eocd,u16(d,end+4)==0,u16(d,end+6)==0,
              let entries=u16(d,end+10),entries<=1000,
              let offset=u32(d,end+16),let size=u32(d,end+12),offset+size<=end else{return []}
        var i=offset,output:[URL]=[],total=0
        for _ in 0..<entries {
            guard i+46<=offset+size,u32(d,i)==0x02014b50,let flag=u16(d,i+8),let method=u16(d,i+10),
                  let crc=u32(d,i+16),let compressed=u32(d,i+20),let expanded=u32(d,i+24),
                  let names=u16(d,i+28),let extra=u16(d,i+30),let comment=u16(d,i+32),
                  let ext=u32(d,i+38),let local=u32(d,i+42),i+46+names+extra+comment<=offset+size else{break}
            let nameBytes=d.subdata(in:i+46..<i+46+names)
            i+=46+names+extra+comment
            guard let name=String(data:nameBytes,encoding:.utf8),
                  !name.hasPrefix("/"),!name.contains("\\"),!name.split(separator:"/",omittingEmptySubsequences:false).contains(".."),
                  !name.hasSuffix("/"),(ext>>16)&0xf000 != 0xa000,flag&1==0,
                  expanded>0,expanded<=160*1024*1024,total+expanded<=320*1024*1024,
                  [0,8].contains(method),let leaf=name.split(separator:"/").last.map(String.init),
                  packageExtensions.contains((leaf as NSString).pathExtension.lowercased()),
                  local+30<=offset,u32(d,local)==0x04034b50,u16(d,local+8)==method,
                  let localNames=u16(d,local+26),let localExtra=u16(d,local+28),
                  local+30+localNames+localExtra<=offset,
                  d.subdata(in:local+30..<local+30+localNames)==nameBytes else{continue}
            let start=local+30+localNames+localExtra
            guard start+compressed<=offset,compressed>0 else{continue}
            let bytes=d.subdata(in:start..<start+compressed)
            var package:Data
            if method==0 {
                guard compressed==expanded else{continue};package=bytes
            } else {
                package=Data(count:expanded+1)
                let count=package.withUnsafeMutableBytes{dst in bytes.withUnsafeBytes{src in
                    compression_decode_buffer(dst.bindMemory(to:UInt8.self).baseAddress!,expanded+1,src.bindMemory(to:UInt8.self).baseAddress!,compressed,nil,COMPRESSION_ZLIB)
                }}
                guard count==expanded else{continue}
                package.removeLast()
            }
            guard crc32(package)==UInt32(crc) else{continue}
            let clean=safeName(leaf)
            guard !clean.isEmpty else{continue}
            let dest=folder.appendingPathComponent(prefix+"-"+clean)
            guard !FileManager.default.fileExists(atPath:dest.path) else{continue}
            try package.write(to:dest,options:[.atomic]);output.append(dest);total+=expanded
        }
        return output
    }
}
