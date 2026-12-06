import Foundation
import Network
import CryptoKit

@MainActor final class UsbLink {
    private let key:SymmetricKey
    private let onChange:()->Void
    private var listener:NWListener?
    private var candidate:NWConnection?
    private var connection:NWConnection?
    private var epoch=UUID()
    private var busy=false
    private let maxFrame=3*1024*1024
    private(set) var status="Waiting for USB"
    var isConnected:Bool {connection != nil}
    init(token:String,onChange:@escaping()->Void = {}) {
        self.onChange=onChange
        let bytes=Array(token.utf8)
        var raw=Data()
        for i in stride(from:0,to:bytes.count,by:2) {
            if let n=UInt8(String(decoding:bytes[i..<i+2],as:UTF8.self),radix:16){raw.append(n)}
        }
        key=SymmetricKey(data:raw)
    }
    func start() throws {
        guard listener==nil else{return}
        let params=NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:47833)
        let l=try NWListener(using:params)
        listener=l
        l.stateUpdateHandler={ [weak self, weak l] state in Task{@MainActor in
            guard let self, let l, self.listener === l else { return }
            switch state {
            case .ready:self.status="USB ready · connect trusted PC"
            case .failed(let error):self.stop();self.status=error.localizedDescription
            case .cancelled:self.stop()
            default:break
            }
        }}
        l.newConnectionHandler={ [weak self] c in Task{@MainActor in self?.accept(c)}}
        l.start(queue:.main)
    }
    func stop(){
        epoch=UUID();listener?.cancel();listener=nil;candidate?.cancel();candidate=nil;connection?.cancel();connection=nil;busy=false;status="USB disabled"
    }
    private func failure(_ text:String)->NSError{NSError(domain:"NextPhoneLink.USB",code:1,userInfo:[NSLocalizedDescriptionKey:text])}
    private func accept(_ c:NWConnection) {
        guard listener != nil, candidate==nil,connection==nil else{c.cancel();return}
        let run=epoch;candidate=c
        c.stateUpdateHandler={ [weak self,weak c] state in
            guard let c else{return}
            Task{@MainActor in
                switch state {
                case .failed,.cancelled:self?.drop(c)
                default:break
                }
            }
        }
        c.start(queue:.main)
        let timeout=Task { [weak self,weak c] in
            try? await Task.sleep(nanoseconds:5_000_000_000)
            if !Task.isCancelled,let c,self?.candidate===c {c.cancel()}
        }
        Task{
            defer{timeout.cancel()}
            do{
                let hello=try await readFrame(c)
                let challenge=try unseal(hello,"NPLUSB-hello")
                guard challenge.count==32,epoch==run,candidate===c else{throw failure("USB handshake invalid")}
                try await writeFrame(try seal(challenge,"NPLUSB-proof"),c)
                guard epoch==run,candidate===c else{throw CancellationError()}
                candidate=nil;connection=c;status="USB authenticated";onChange()
            }catch{drop(c);c.cancel()}
        }
    }
    private func drop(_ c:NWConnection){
        if candidate===c{candidate=nil}
        if connection===c{connection=nil;status="Waiting for USB"}
    }
    private func seal(_ data:Data,_ aad:String)throws->Data{
        guard let result=try AES.GCM.seal(data,using:key,authenticating:Data(aad.utf8)).combined else{throw failure("USB encryption failed")}
        return result
    }
    private func unseal(_ data:Data,_ aad:String)throws->Data{
        try AES.GCM.open(AES.GCM.SealedBox(combined:data),using:key,authenticating:Data(aad.utf8))
    }
    private func read(_ n:Int,_ c:NWConnection)async throws->Data{
        var data=Data()
        while data.count<n {
            let remaining=n-data.count
            let block:Data=try await withCheckedThrowingContinuation{cont in
                c.receive(minimumIncompleteLength:1,maximumLength:remaining){bytes,_,_,error in
                    if let error{cont.resume(throwing:error)}
                    else if let bytes,!bytes.isEmpty{cont.resume(returning:bytes)}
                    else{cont.resume(throwing:NSError(domain:"NextPhoneLink.USB",code:2,userInfo:[NSLocalizedDescriptionKey:"USB disconnected"]))}
                }
            }
            data.append(block)
        }
        return data
    }
    private func readFrame(_ c:NWConnection)async throws->Data{
        let header=try await read(4,c)
        let len=header.enumerated().reduce(0){$0 | (Int($1.element)<<($1.offset*8))}
        guard len>=28,len<=maxFrame else{throw failure("Invalid USB frame")}
        return try await read(len,c)
    }
    private func writeFrame(_ body:Data,_ c:NWConnection)async throws{
        guard body.count<=maxFrame else{throw failure("USB frame too large")}
        let n=UInt32(body.count)
        var frame=Data([UInt8(truncatingIfNeeded:n),UInt8(truncatingIfNeeded:n>>8),UInt8(truncatingIfNeeded:n>>16),UInt8(truncatingIfNeeded:n>>24)])
        frame.append(body)
        try await withCheckedThrowingContinuation{(cont:CheckedContinuation<Void,Error>) in
            c.send(content:frame,completion:.contentProcessed{error in
                if let error{cont.resume(throwing:error)}else{cont.resume()}
            })
        }
    }
    func exchange(_ payload:Data)async throws->Data{
        try start()
        guard !busy else{throw failure("USB busy")}
        let run=epoch
        for _ in 0..<20 {
            if connection != nil{break}
            try await Task.sleep(nanoseconds:100_000_000)
            guard run==epoch else{throw CancellationError()}
        }
        guard let c=connection else{throw failure(status)}
        busy=true
        let request=try? JSONDecoder().decode(FileRequest.self,from:payload)
        let finalUpload:Bool
        if let r=request,r.op=="put",let offer=r.offer,r.offset>=0,r.offset<=offer.size {
            finalUpload=Int64(r.data?.count ?? 0)==offer.size-r.offset
        }else{finalUpload=false}
        let timeout=Task{ [weak c] in
            try? await Task.sleep(nanoseconds:finalUpload ? 600_000_000_000 : 30_000_000_000)
            if !Task.isCancelled{c?.cancel()}
        }
        defer{timeout.cancel();if run==epoch{busy=false}}
        do{
            let encrypted=try seal(payload,"NPLUSB-request")
            try await writeFrame(encrypted,c)
            let response=try unseal(try await readFrame(c),"NPLUSB-response")
            guard response.count>=12,Data(response.prefix(12))==Data(encrypted.prefix(12)),run==epoch else{throw failure("USB response authentication failed")}
            return Data(response.dropFirst(12))
        }catch{drop(c);c.cancel();throw error}
    }
}
