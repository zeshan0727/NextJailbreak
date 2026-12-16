import Foundation
import CryptoKit

// Local-only export reader. Each top-level object is parsed separately to avoid
// loading an entire multi-gigabyte account archive into memory.
struct ImportedMessage {
    let role:String
    let text:String
    let date:Date
}
struct ImportedConversation {
    let sourceID:String
    let title:String
    let project:String
    let date:Date
    let messages:[ImportedMessage]
}
struct HistoryReport {
    var imported=0
    var duplicates=0
    var skipped=0
}
enum HistoryImportError:LocalizedError {
    case format,recordTooLarge,invalidArchive
    var errorDescription:String? {
        switch self {
        case .format:return "Select the extracted conversations.json (or conversations-*.json) from your ChatGPT data export."
        case .recordTooLarge:return "One conversation is larger than this importer's 24 MB record limit."
        case .invalidArchive:return "The conversation JSON is incomplete or malformed."
        }
    }
}
enum HistoryImporter {
    // ChatGPT export records are JSON dictionaries inside a top-level array.
    // String-aware lexical scan: brackets and braces in message text stay literal.
    static func read(_ url:URL, onRecord:([String:Any]) throws->Void) throws {
        guard let stream=InputStream(url:url) else {throw HistoryImportError.format}
        stream.open();defer{stream.close()}
        var buffer=[UInt8](repeating:0,count:64*1024), record=Data()
        var started=false,finished=false,inString=false,escaped=false,bom=0
        let capacity=buffer.count
        var depth=0,expectValue=true,hasValue=false
        let white:Set<UInt8>=[9,10,13,32]
        while true {
            let n=stream.read(&buffer,maxLength:capacity)
            if n<0 {throw stream.streamError ?? HistoryImportError.invalidArchive}
            if n==0 {break}
            for byte in buffer.prefix(n) {
                if !started {
                    // Allow UTF-8 BOM before the array.
                    if bom==0 && byte==0xEF {bom=1;continue}
                    if bom==1 {guard byte==0xBB else {throw HistoryImportError.format};bom=2;continue}
                    if bom==2 {guard byte==0xBF else {throw HistoryImportError.format};bom=3;continue}
                    if white.contains(byte) {continue}
                    guard byte==91 else{throw HistoryImportError.format};started=true;continue
                }
                if finished {guard white.contains(byte) else{throw HistoryImportError.invalidArchive};continue}
                if depth==0 {
                    if white.contains(byte){continue}
                    if byte==93 {
                        guard !expectValue || !hasValue else {throw HistoryImportError.invalidArchive}
                        finished=true;continue
                    }
                    if byte==44 && !expectValue {expectValue=true;continue}
                    guard byte==123,expectValue else{throw HistoryImportError.invalidArchive}
                    record=Data([byte]);depth=1;inString=false;escaped=false;continue
                }
                record.append(byte)
                if record.count>24*1024*1024 {throw HistoryImportError.recordTooLarge}
                if inString {
                    if escaped {escaped=false}
                    else if byte==92 {escaped=true}
                    else if byte==34 {inString=false}
                } else {
                    if byte==34 {inString=true}
                    else if byte==123 || byte==91 {depth+=1}
                    else if byte==125 || byte==93 {depth-=1}
                }
                if depth==0 {
                    guard let object=try JSONSerialization.jsonObject(with:record) as? [String:Any] else {throw HistoryImportError.invalidArchive}
                    try onRecord(object);hasValue=true;expectValue=false;record=Data()
                }
            }
        }
        guard started,finished,depth==0 else {throw HistoryImportError.invalidArchive}
    }
    static func date(_ value:Any?, fallback:Date)->Date {
        if let n=value as? NSNumber {
            let t=n.doubleValue
            if t.isFinite && t>=0 && t<=32_503_680_000 {return Date(timeIntervalSince1970:t)}
        }
        if let s=value as? String {
            if let t=Double(s),t.isFinite,t>=0,t<=32_503_680_000{return Date(timeIntervalSince1970:t)}
            if let d=ISO8601DateFormatter().date(from:s){return d}
        }
        return fallback
    }
    static func message(_ raw:[String:Any], fallback:Date)->ImportedMessage? {
        let role=(raw["author"] as? [String:Any])?["role"] as? String ?? raw["role"] as? String ?? ""
        guard ["user","assistant"].contains(role) else{return nil}
        let metadata=raw["metadata"] as? [String:Any] ?? [:]
        guard metadata["is_visually_hidden_from_conversation"] as? Bool != true, metadata["is_user_system_message"] as? Bool != true else{return nil}
        var parts:[String]=[]
        if let content=raw["content"] as? [String:Any] {
            let type=content["content_type"] as? String ?? ""
            if type=="thoughts" || type=="reasoning_recap" {return nil}
            if let items=content["parts"] as? [Any] {
                for item in items {
                    if let s=item as? String {parts.append(s)}
                    else if let p=item as? [String:Any] {
                        if let s=p["text"] as? String {parts.append(s)}
                        else if p["asset_pointer"] != nil {parts.append("[Attachment referenced in original conversation; binary not imported]")}
                        else if let k=p["content_type"] as? String, k.contains("image") || k.contains("audio"){parts.append("[Media attachment not imported]")}
                    }
                }
            }
            if parts.isEmpty,let t=content["text"] as? String{parts.append(t)}
        } else if let s=raw["content"] as? String {parts.append(s)}
        else if let s=raw["text"] as? String {parts.append(s)}
        let text=parts.joined(separator:"\n")
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return nil}
        return ImportedMessage(role:role,text:text,date:date(raw["create_time"] ?? raw["date"],fallback:fallback))
    }
    static func convert(_ record:[String:Any])->ImportedConversation? {
        let fallback=Date(timeIntervalSince1970:0)
        let created=date(record["create_time"],fallback:fallback)
        let updated=date(record["update_time"],fallback:created)
        let title=(record["title"] as? String ?? "Imported conversation").trimmingCharacters(in:.whitespacesAndNewlines)
        let projectName=(record["project"] as? [String:Any])?["name"] as? String ?? record["project_name"] as? String
        let projectID=record["project_id"] as? String ?? (record["project"] as? [String:Any])?["id"] as? String
        let project=projectName.flatMap{$0.isEmpty ? nil : $0} ?? projectID.flatMap{$0.isEmpty ? nil : "Imported project · "+$0} ?? "Imported history"
        var messages:[ImportedMessage]=[]
        if let map=record["mapping"] as? [String:[String:Any]],!map.isEmpty {
            // Prefer the active ChatGPT branch rather than interleaving regenerated
            // responses. If the export has no current node, choose its latest leaf.
            let parents=Set(map.values.compactMap{$0["parent"] as? String})
            let leaf=map.keys.filter{!parents.contains($0)}.sorted{a,b in
                let da=date((map[a]?["message"] as? [String:Any])?["create_time"],fallback:created)
                let db=date((map[b]?["message"] as? [String:Any])?["create_time"],fallback:created)
                return da==db ? a<b : da<db
            }.last
            var cursor=(record["current_node"] as? String).flatMap{map[$0] != nil ? $0 : nil} ?? leaf
            var visited=Set<String>()
            while let id=cursor,let node=map[id],visited.insert(id).inserted {
                if let raw=node["message"] as? [String:Any],let m=message(raw,fallback:created){messages.append(m)}
                cursor=node["parent"] as? String
            }
            messages.reverse()
        } else if let flat=record["messages"] as? [[String:Any]] {
            messages=flat.compactMap{message($0,fallback:created)}
        }
        guard !messages.isEmpty else {return nil}
        let rawID=(record["id"] as? String ?? record["conversation_id"] as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        let sourceID:String
        if !rawID.isEmpty{sourceID=rawID}
        else {
            let sample=title+"\u{1f}"+messages.map{$0.role+"\u{1e}"+$0.text}.joined(separator:"\u{1f}")
            sourceID=SHA256.hash(data:Data(sample.utf8)).map{String(format:"%02x",$0)}.joined()
        }
        return ImportedConversation(sourceID:sourceID,title:title.isEmpty ? "Imported conversation":title,project:project,date:updated,messages:messages)
    }
}
