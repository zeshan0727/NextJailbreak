import Foundation
import CryptoKit

struct LocalTransfer: Codable, Identifiable {
    var offer: FileOffer; var outgoing: Bool; var progress: Int64 = 0; var confirmed = false; var renamedName: String? = nil; var folderName:String? = nil; var deleted:Bool? = nil
    var id: String { offer.id }
}
struct TransferRow: Identifiable {
    var id: String; var name: String; var direction: String; var size: Int64; var progress: Int64; var status: String; var url: URL?
}
@MainActor final class FileTransfers {
    private let root: URL
    private let fm = FileManager.default
    let syncFolder:URL
    private let documents:URL
    private var observed:[String:FolderStamp]=[:]
    private var processed:[String:FolderStamp]=[:]
    private struct FolderStamp:Equatable {var size:Int;var date:Date}
    private var entries: [LocalTransfer] = []
    private var preferUpload = true
    private let chunk: Int64 = 24*1024
    var hasPending: Bool { entries.contains { $0.deleted != true && !$0.confirmed } }
    init(token: String) throws {
        let key = SHA256.hash(data:Data(token.utf8)).map{String(format:"%02x",$0)}.joined()
        root = fm.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("transfers").appendingPathComponent(key)
        documents = fm.urls(for:.documentDirectory,in:.userDomainMask)[0]
        syncFolder = documents.appendingPathComponent("Sync-"+String(key.prefix(8)),isDirectory:true)
        try fm.createDirectory(at:syncFolder,withIntermediateDirectories:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        for dir in try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil) {
            guard let data = try? Data(contentsOf:dir.appendingPathComponent("meta.json")),let entry = try? JSONDecoder().decode(LocalTransfer.self,from:data),entry.offer.valid,dir.lastPathComponent == entry.id else {continue}
            entries.append(entry)
        }
    }
    private func dir(_ e:LocalTransfer)->URL { root.appendingPathComponent(e.id) }
    private func payload(_ e:LocalTransfer)->URL { dir(e).appendingPathComponent("data").appendingPathComponent(e.renamedName ?? e.offer.name) }
    private func part(_ e:LocalTransfer)->URL { dir(e).appendingPathComponent("partial") }
    private func length(_ url:URL)->Int64 { ((try? fm.attributesOfItem(atPath:url.path)[.size]) as? NSNumber)?.int64Value ?? 0 }
    nonisolated private static func digestFile(_ url:URL)throws->String {
        let handle=try FileHandle(forReadingFrom:url);defer{try? handle.close()}
        var hash=SHA256()
        while let data=try handle.read(upToCount:1024*1024),!data.isEmpty {hash.update(data:data)}
        return hash.finalize().map{String(format:"%02x",$0)}.joined()
    }
    private func digest(_ url:URL)throws->String {try Self.digestFile(url)}
    private func asyncDigest(_ url:URL)async throws->String {
        try await Task.detached(priority:.utility){try Self.digestFile(url)}.value
    }
    private func save(_ e:LocalTransfer) throws {
        try fm.createDirectory(at:dir(e),withIntermediateDirectories:true)
        try JSONEncoder().encode(e).write(to:dir(e).appendingPathComponent("meta.json"),options:.atomic)
        if let i=entries.firstIndex(where:{$0.id==e.id}) {entries[i]=e} else {entries.append(e)}
    }
    private func error(_ message:String)->NSError { NSError(domain:"NextPhoneLink.Files",code:1,userInfo:[NSLocalizedDescriptionKey:message]) }
    private var imports=0
    func add(_ url:URL,fromSync:Bool=false) async throws {
        guard entries.filter({$0.deleted != true && $0.outgoing && !$0.confirmed}).count+imports<50 else{throw error("Outgoing queue full")}
        imports+=1;defer{imports-=1}
        let id=UUID().uuidString.lowercased()
        let staging=root.appendingPathComponent(id)
        let name=url.lastPathComponent
        guard FileOffer(id:id,name:name,size:1,hash:String(repeating:"a",count:64)).valid else{throw error("Invalid filename")}
        let target=staging.appendingPathComponent("data").appendingPathComponent(name)
        do{
            let offer=try await Task.detached(priority:.utility){ () throws -> FileOffer in
                let fm=FileManager.default
                let accessed=url.startAccessingSecurityScopedResource();defer{if accessed{url.stopAccessingSecurityScopedResource()}}
                let info=try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
                guard info.isRegularFile==true,let size=info.fileSize,size>0 else{throw NSError(domain:"NextPhoneLink.Files",code:1,userInfo:[NSLocalizedDescriptionKey:"Choose a non-empty file."])}
                try fm.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
                try fm.copyItem(at:url,to:target)
                let actual=try fm.attributesOfItem(atPath:target.path)[.size] as? NSNumber
                guard let actual,actual.int64Value>0 else{throw NSError(domain:"NextPhoneLink.Files",code:1,userInfo:[NSLocalizedDescriptionKey:"File copy failed."])}
                return FileOffer(id:id,name:name,size:actual.int64Value,hash:try Self.digestFile(target))
            }.value
            guard offer.valid else{throw error("Invalid file metadata")}
            if fromSync && entries.contains(where:{$0.offer.hash==offer.hash && $0.offer.size==offer.size}) {try? fm.removeItem(at:staging);return}
            try save(LocalTransfer(offer:offer,outgoing:true,folderName:fromSync ? name : nil))
        }catch{try? fm.removeItem(at:staging);throw error}
    }
    private func freeName(_ name:String)->URL {
        let ns=name as NSString
        let ext=ns.pathExtension
        let stem=ns.deletingPathExtension
        for i in 0..<10000 {
            let n=i==0 ? name : stem+" (\(i))"+(ext.isEmpty ? "" : "."+ext)
            let target=syncFolder.appendingPathComponent(n)
            if !fm.fileExists(atPath:target.path){return target}
        }
        return syncFolder.appendingPathComponent(UUID().uuidString+"-"+name)
    }
    private func exportToFolder(_ e:LocalTransfer) async throws {
        guard e.folderName==nil,fm.fileExists(atPath:payload(e).path) else{return}
        let target=freeName(e.renamedName ?? e.offer.name)
        let temp=syncFolder.appendingPathComponent(".npl-"+UUID().uuidString+".tmp")
        defer{try? fm.removeItem(at:temp)}
        let source=payload(e), expected=e.offer.hash
        let verified=try await Task.detached(priority:.utility){
            try FileManager.default.copyItem(at:source,to:temp)
            return try Self.digestFile(temp)==expected
        }.value
        guard verified else{throw error("Folder export checksum mismatch")}
        try fm.moveItem(at:temp,to:target)
        var next=e;next.folderName=target.lastPathComponent
        try save(next)
    }
    func scanFolder() async throws {
        try fm.createDirectory(at:syncFolder,withIntermediateDirectories:true)
        var issue:Error?
        for e in entries where e.deleted != true && e.folderName==nil {
            do{try await exportToFolder(e)}catch{issue=error}
        }
        let keys:Set<URLResourceKey>=[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey,.contentModificationDateKey]
        var candidates:[URL]=[]
        for folder in [documents,syncFolder] {
            if let urls=try? fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles]){candidates.append(contentsOf:urls)}
        }
        var live=Set<String>();var added=0
        for url in candidates.prefix(5000) {
            let name=url.lastPathComponent
            if name.hasPrefix("~$") || name.lowercased().hasSuffix(".tmp") || name.lowercased().hasSuffix(".part"){continue}
            guard let info=try? url.resourceValues(forKeys:keys),info.isRegularFile==true,info.isSymbolicLink != true,let size=info.fileSize,size>0,let date=info.contentModificationDate else{continue}
            let identity=url.path
            live.insert(identity);let stamp=FolderStamp(size:size,date:date)
            guard observed[identity]==stamp else{observed[identity]=stamp;continue}
            guard Date().timeIntervalSince(date)>2,added<8,processed[identity] != stamp else{continue}
            do {
                let hash=try await asyncDigest(url)
                guard length(url)==Int64(size),(try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate)==date else{continue}
                if entries.contains(where:{$0.offer.hash==hash&&$0.offer.size==Int64(size)}){processed[identity]=stamp;continue}
                // Root-level documents are imported in place, not removed from Files.
                try await add(url,fromSync:url.deletingLastPathComponent().standardizedFileURL==syncFolder.standardizedFileURL)
                processed[identity]=stamp;added+=1
            } catch {issue=error;continue}
        }
        observed=observed.filter{live.contains($0.key)}
        processed=processed.filter{live.contains($0.key)}
        if let issue{throw issue}
    }
    private func renameFolderCopy(_ e:LocalTransfer,to name:String)throws->String? {
        guard let old=e.folderName else{return nil}
        let source=syncFolder.appendingPathComponent(old)
        if old==name{return old}
        guard fm.fileExists(atPath:source.path) else{return old}
        guard try digest(source)==e.offer.hash else{return old}
        let target=freeName(name)
        try fm.moveItem(at:source,to:target)
        return target.lastPathComponent
    }
    var rows:[TransferRow] {
        entries.reversed().compactMap { e in
            if e.deleted == true {return nil}
            if let name=e.folderName,e.confirmed,!fm.fileExists(atPath:syncFolder.appendingPathComponent(name).path){return nil}
            let available=fm.fileExists(atPath:payload(e).path)
            let progress=e.outgoing ? e.progress : available ? e.offer.size : length(part(e))
            return TransferRow(id:e.id,name:e.folderName ?? e.renamedName ?? e.offer.name,direction:e.outgoing ? "To Windows" : "From Windows",size:e.offer.size,progress:progress,status:e.outgoing ? (e.confirmed ? "Delivered" : "Queued / sending") : (available ? "Received" : "Receiving"),url:available ? (e.folderName.map{syncFolder.appendingPathComponent($0)} ?? payload(e)) : nil)
        }
    }
    func renameLocal(_ id:String,to raw:String)throws {
        guard let e=entries.first(where:{$0.id==id && $0.confirmed && $0.deleted != true}), let old=e.folderName else{throw error("Wait until the file is delivered and saved.")}
        let name=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        let offer=FileOffer(id:e.id,name:name,size:e.offer.size,hash:e.offer.hash)
        guard offer.valid, (name as NSString).pathExtension.lowercased()==(old as NSString).pathExtension.lowercased() else{throw error("Use a valid filename and keep the original extension.")}
        if old==name{return}
        let src=syncFolder.appendingPathComponent(old), dst=syncFolder.appendingPathComponent(name)
        guard !fm.fileExists(atPath:dst.path), try digest(src)==e.offer.hash else{throw error("File changed or name already exists.")}
        var next=e; next.folderName=name
        try fm.moveItem(at:src,to:dst)
        do{try save(next)}catch{try? fm.moveItem(at:dst,to:src);throw error}
    }
    func removeLocal(_ id:String)throws {
        guard let e=entries.first(where:{$0.id==id && $0.confirmed}),let name=e.folderName else{throw error("Wait until the file is delivered and saved.")}
        let target=syncFolder.appendingPathComponent(name)
        guard try digest(target)==e.offer.hash else{throw error("File changed. Delete it directly in Files instead.")}
        // Preserve the completed transfer metadata and internal payload; hiding the deleted
        // exported copy prevents auto-import and avoids changing the remote file.
        try fm.removeItem(at:target)
    }
    func applyRenames(_ offers:[FileOffer]) throws {
        for offer in offers where offer.valid {
            guard let i=entries.firstIndex(where:{$0.id==offer.id && $0.confirmed && $0.deleted != true && $0.offer.hash==offer.hash && $0.offer.size==offer.size}) else{continue}
            let old=entries[i]
            if old.renamedName ?? old.offer.name == offer.name {continue}
            guard (offer.name as NSString).pathExtension.lowercased()==(old.offer.name as NSString).pathExtension.lowercased() else{continue}
            var updated=old;updated.renamedName=offer.name
            let source=payload(old),target=payload(updated)
            if fm.fileExists(atPath:source.path) {
                if fm.fileExists(atPath:target.path) {throw error("Rename target already exists")}
                try fm.moveItem(at:source,to:target)
                do{updated.folderName=try renameFolderCopy(old,to:offer.name);try save(updated)}catch{try? fm.moveItem(at:target,to:source);throw error}
            } else if fm.fileExists(atPath:target.path) {
                guard try digest(target)==offer.hash else{throw error("Renamed file checksum mismatch")}
                updated.folderName=try renameFolderCopy(old,to:offer.name);try save(updated)
            } else {throw error("Original file unavailable for rename")}
        }
    }
    func applyDeletion(_ offer:FileOffer)throws {
        guard offer.valid else{throw error("Invalid deletion record")}
        guard let e=entries.first(where:{$0.id==offer.id}) else{return}
        guard e.offer.hash==offer.hash,e.offer.size==offer.size else{throw error("Deletion identity mismatch")}
        if e.deleted==true{return}
        guard e.confirmed else{throw error("Deletion deferred until transfer is complete")}
        // Never remove an edited file, a symlink or a different file with the same name.
        if let name=e.folderName {
            let url=syncFolder.appendingPathComponent(name)
            if fm.fileExists(atPath:url.path){
                let values=try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey])
                guard values.isSymbolicLink != true,values.isRegularFile==true,
                      try digest(url)==offer.hash else{throw error("Changed local copy preserved: "+name)}
                try fm.removeItem(at:url)
            }
        }
        var next=e;next.deleted=true;try save(next)
    }
    func nextRequest(fast:Bool=false) throws -> FileRequest {
        let chunk:Int64=fast ? 1024*1024 : self.chunk
        let upload=entries.first{$0.deleted != true && $0.outgoing && !$0.confirmed}
        let incoming=entries.first{$0.deleted != true && !$0.outgoing && !$0.confirmed}
        defer{preferUpload.toggle()}
        if let e=upload,preferUpload || incoming==nil {
            let handle=try FileHandle(forReadingFrom:payload(e));defer{try? handle.close()}
            let offset=max(0,min(e.progress,e.offer.size))
            try handle.seek(toOffset:UInt64(offset))
            let bytes=try handle.read(upToCount:Int(min(chunk,e.offer.size-offset))) ?? Data()
            return FileRequest(op:"put",id:e.id,offer:e.offer,offset:offset,data:bytes)
        }
        if let e=incoming {
            if fm.fileExists(atPath:payload(e).path) {return FileRequest(op:"ack",id:e.id)}
            return FileRequest(op:"get",id:e.id,offset:length(part(e)),limit:Int(chunk))
        }
        return FileRequest(op:"list")
    }
    func apply(_ response:FileReply,to request:FileRequest) async throws {
        if let message=response.error {
            if request.op=="put",message.contains("Checksum mismatch"),let i=entries.firstIndex(where:{$0.id==request.id}) {var e=entries[i];e.progress=0;try save(e)}
            throw error(message)
        }
        if request.op=="list" {
            for offer in response.files ?? [] where offer.valid && !entries.contains(where:{$0.id==offer.id}) {
                if entries.filter({$0.deleted != true && !$0.outgoing && !$0.confirmed}).count>=50 {break}
                try save(LocalTransfer(offer:offer,outgoing:false))
            }
            return
        }
        guard let i=entries.firstIndex(where:{$0.id==request.id}) else {throw error("Transfer unavailable")}
        var e=entries[i]
        guard response.offset>=0,response.offset<=e.offer.size else{throw error("Invalid transfer offset")}
        switch request.op {
        case "put": e.progress=response.offset;e.confirmed=response.offset==e.offer.size;try save(e)
        case "ack": e.confirmed=true;try save(e)
        case "get":
            guard let data=response.data,data.count<=request.limit,request.offset<=e.offer.size,Int64(data.count)<=e.offer.size-request.offset,response.offset==request.offset+Int64(data.count),request.offset==length(part(e)),!data.isEmpty else{throw error("Invalid file chunk")}
            if !fm.fileExists(atPath:part(e).path) {try Data().write(to:part(e))}
            let handle=try FileHandle(forWritingTo:part(e));defer{try? handle.close()}
            try handle.seek(toOffset:UInt64(request.offset));try handle.write(contentsOf:data);try handle.synchronize()
            if response.offset==e.offer.size {
                try handle.close()
                guard try await asyncDigest(part(e))==e.offer.hash else{try fm.removeItem(at:part(e));throw error("File checksum mismatch; retrying")}
                try fm.createDirectory(at:payload(e).deletingLastPathComponent(),withIntermediateDirectories:true)
                try fm.moveItem(at:part(e),to:payload(e))
                ReceiveNotifications.shared.received(id:e.id,name:e.renamedName ?? e.offer.name)
                try await exportToFolder(e)
            }
        default:throw error("Unknown transfer operation")
        }
    }
}
