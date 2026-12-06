import Foundation
import CoreBluetooth
import CryptoKit

@MainActor final class BluetoothLink: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private var central: CBCentralManager!
    private var peer: CBPeripheral?
    private var characteristic: CBCharacteristic?
    private let service: CBUUID
    private let channel = CBUUID(string: "D953735D-5E9F-44F3-A4E1-E2F996350E01")
    private let signal = CBUUID(string:"D953735D-5E9F-44F3-A4E1-E2F996350E02")
    private let onChange:()->Void
    private let key: SymmetricKey
    private var continuation: CheckedContinuation<Data, Error>?
    private var outgoing = Data(), incoming = Data(), requestNonce = Data()
    private var offset = 0
    private var phase = 0
    private var burstEnabled = true
    private var bursting = false
    private var startedExchange = false
    private var burstId = Data()
    private var original = Data()
    private var timer: Task<Void,Never>?
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
    init(token: String,onChange:@escaping()->Void = {}) {
        self.onChange=onChange
        let raw = Data(stride(from: 0,to: token.count,by: 2).compactMap { i in
            let start = token.index(token.startIndex,offsetBy:i)
            return UInt8(token[start..<token.index(start,offsetBy:2)],radix:16)
        })
        key = SymmetricKey(data: raw)
        service = CBUUID(data: Data(SHA256.hash(data:raw).prefix(16)))
        super.init()
        central = CBCentralManager(delegate:self,queue:nil)
    }
    func exchange(_ plain: Data) async throws -> Data {
        guard continuation == nil else { throw Failure(message:"Bluetooth busy") }
        let box = try AES.GCM.seal(plain,using:key,authenticating:Data("NPL1-request".utf8))
        guard let data = box.combined, data.count <= 65536 else { throw Failure(message:"Bluetooth snapshot too large") }
        original = plain; startedExchange = false; bursting = false; outgoing = data; requestNonce = Data(data.prefix(12)); incoming = Data(); offset = 0; phase = 0
        do { return try await performExchange() } catch {
            guard bursting else { throw error }
            burstEnabled = false; bursting = false
            return try await exchange(plain)
        }
    }
    private func armTimeout(_ seconds:UInt64){
        timer?.cancel()
        timer=Task{[weak self] in
            try? await Task.sleep(nanoseconds:seconds*1_000_000_000)
            if !Task.isCancelled {self?.fail("Bluetooth timed out; reconnecting automatically")}
        }
    }
    private func performExchange() async throws -> Data {
        return try await withCheckedThrowingContinuation { cont in
            continuation = cont
            armTimeout(peer?.state == .connected && characteristic != nil ? 90 : 8)
            begin()
        }
    }
    private func begin() {
        guard continuation != nil else { return }
        switch central.state {
        case .poweredOn:
            if let peer, peer.state == .connected, let characteristic { startTransfer(peer,characteristic) }
            else if let peer, peer.state == .connecting { return }
            else { central.scanForPeripherals(withServices:[service],options:nil) }
        case .unknown,.resetting: break
        case .poweredOff: fail("Turn on Bluetooth")
        case .unauthorized: fail("Allow Bluetooth access in Settings")
        case .unsupported: fail("Bluetooth LE unavailable")
        @unknown default: fail("Bluetooth unavailable")
        }
    }
    private func finish(_ result: Result<Data,Error>) {
        guard let cont = continuation else { return }
        continuation = nil; timer?.cancel(); timer = nil; central.stopScan(); cont.resume(with:result)
    }
    private func fail(_ message: String) {
        finish(.failure(Failure(message:message)))
        if let peer { central.cancelPeripheralConnection(peer) }
        peer = nil; characteristic = nil
    }
    func stop() { fail("Bluetooth disconnected") }
    func yieldDiscoveryForUSB(){if continuation != nil && !startedExchange {fail("USB is ready; switching transport")}}
    func centralManagerDidUpdateState(_ central: CBCentralManager) { begin() }
    func centralManager(_ central: CBCentralManager,didDiscover peripheral: CBPeripheral,advertisementData: [String:Any],rssi RSSI:NSNumber) {
        guard continuation != nil else { return }
        central.stopScan(); peer = peripheral; peripheral.delegate = self; central.connect(peripheral,options:nil)
    }
    func centralManager(_ central:CBCentralManager,didConnect peripheral:CBPeripheral) {
        guard peer?.identifier == peripheral.identifier else { return }
        peripheral.discoverServices([service])
    }
    func centralManager(_ central:CBCentralManager,didFailToConnect peripheral:CBPeripheral,error:Error?) {
        if peer?.identifier == peripheral.identifier { fail(error?.localizedDescription ?? "Bluetooth connection failed") }
    }
    func centralManager(_ central:CBCentralManager,didDisconnectPeripheral peripheral:CBPeripheral,error:Error?) {
        if peer?.identifier == peripheral.identifier { fail(error?.localizedDescription ?? "Bluetooth disconnected") }
    }
    func peripheral(_ peripheral:CBPeripheral,didDiscoverServices error:Error?) {
        guard error == nil,let s = peripheral.services?.first(where:{$0.uuid == service}) else { fail("PC Bluetooth service unavailable");return }
        peripheral.discoverCharacteristics([channel,signal],for:s)
    }
    func peripheral(_ peripheral:CBPeripheral,didDiscoverCharacteristicsFor service:CBService,error:Error?) {
        guard continuation != nil, error == nil,let c = service.characteristics?.first(where:{$0.uuid == channel}) else { fail("PC Bluetooth channel unavailable");return }
        characteristic = c
        if let notice=service.characteristics?.first(where:{$0.uuid==signal && $0.properties.contains(.notify)}){peripheral.setNotifyValue(true,for:notice)}
        startTransfer(peripheral,c)
    }
    private func startTransfer(_ p:CBPeripheral,_ c:CBCharacteristic) {
        startedExchange=true
        armTimeout(90)
        bursting = burstEnabled && outgoing.count > 1024 && c.properties.contains(.writeWithoutResponse)
        if bursting {
            burstId=Data(requestNonce.prefix(4))
            let size=UInt32(outgoing.count).littleEndian
            var header=Data([3]);header.append(burstId)
            var count=size;withUnsafeBytes(of:&count){header.append(contentsOf:$0)}
            phase=3;p.writeValue(header,for:c,type:.withResponse)
        } else {phase=0;p.writeValue(Data([0]),for:c,type:.withResponse)}
    }
    private func pump(_ p:CBPeripheral) {
        guard continuation != nil,phase==4,let c=characteristic else{return}
        let capacity=min(500,p.maximumWriteValueLength(for:.withoutResponse))-9
        guard capacity>0 else{fail("Invalid Bluetooth packet size");return}
        while offset<outgoing.count && p.canSendWriteWithoutResponse {
            let n=min(capacity,outgoing.count-offset)
            var frame=Data([4]);frame.append(burstId)
            var index=UInt32(offset).littleEndian;withUnsafeBytes(of:&index){frame.append(contentsOf:$0)}
            frame.append(outgoing[offset..<offset+n]);offset += n
            p.writeValue(frame,for:c,type:.withoutResponse)
        }
        if offset==outgoing.count && p.canSendWriteWithoutResponse {
            phase=1;var finish=Data([5]);finish.append(burstId);p.writeValue(finish,for:c,type:.withResponse)
        }
    }
    func peripheralIsReady(toSendWriteWithoutResponse peripheral:CBPeripheral) {pump(peripheral)}
    func peripheral(_ peripheral:CBPeripheral,didWriteValueFor characteristic:CBCharacteristic,error:Error?) {
        guard continuation != nil else { return }
        if let error { fail(error.localizedDescription); return }
        if phase == 3 { phase=4;pump(peripheral);return }
        if phase == 1 { phase = 2; peripheral.readValue(for:characteristic);return }
        let n = min(180,peripheral.maximumWriteValueLength(for:.withResponse)-1,outgoing.count-offset)
        if n > 0 {
            var frame = Data([1]);frame.append(outgoing[offset..<offset+n]);offset += n
            peripheral.writeValue(frame,for:characteristic,type:.withResponse)
        } else { phase = 1;peripheral.writeValue(Data([2]),for:characteristic,type:.withResponse) }
    }
    func peripheral(_ peripheral:CBPeripheral,didUpdateValueFor characteristic:CBCharacteristic,error:Error?) {
        if characteristic.uuid==signal{if error==nil{onChange()};return}
        guard continuation != nil, phase == 2 else { return }
        guard error == nil,let frame=characteristic.value,let flag=frame.first,flag<=1 else { fail(error?.localizedDescription ?? "Invalid Bluetooth response");return }
        incoming.append(frame.dropFirst())
        guard incoming.count<=65540 else { fail("Bluetooth response too large");return }
        if flag == 0 { peripheral.readValue(for:characteristic);return }
        do {
            let box = try AES.GCM.SealedBox(combined:incoming)
            let plain = try AES.GCM.open(box,using:key,authenticating:Data("NPL1-response".utf8))
            guard plain.count>=12, Data(plain.prefix(12)) == requestNonce else { throw Failure(message:"Bluetooth response authentication failed") }
            finish(.success(Data(plain.dropFirst(12))))
        } catch { fail(error.localizedDescription) }
    }
}
